# frozen_string_literal: true
# Builds tags from inline RBS comments, as the +rbs+ gem reads them:
#
#   # @rbs name: String -- the name to greet
#   # @rbs return: String
#   def greet(name) end
#
#   #: (Integer) -> Integer
#   def double(n) end
#
#   def count #: Integer
#   end
#
#   attr_reader :name #: String
#   MAX = 10 #: Integer
#
# Explicit YARD tags win over the tags built from these comments.
module YARD::Handlers::Ruby::InlineRBSHandlerMethods
  include YARD::Handlers::RBS::SignatureTagMethods

  # A docstring line from a `#:` comment.
  COLON_LINE = /\A:(?:\s+(.*)|\z)/

  CONTINUATION_LINE = /\A\|(.*)\z/

  # The start of an RBS method type, such as `(Integer) -> String`,
  # `[T] (T) -> T`, `{ () -> void } -> void`, `?{ ... } -> void` or `-> T`.
  METHOD_TYPE_START = /\A(?:[(\[{?]|->)/

  # A doc-style `@rbs` annotation: `name: Type`, `*name: Type`,
  # `**name: Type` or `&name: Type`, with an optional `-- description`.
  PARAM_ANNOTATION = /\A(\*\*|\*|&)?(\w*):\s*(.*?)(?:\s*--(?:\s+(.*))?)?\z/m

  # Strips `#:` comments from the docstring before it is parsed, keeping
  # the method types for {#apply_inline_rbs_method}.
  def register_docstring(object, docstring = statement.comments, stmt = statement)
    @inline_rbs_method_types = []
    docstring = docstring.join("\n") if Array === docstring
    if docstring =~ COLON_LINE && trailing_comment?(stmt)
      # Parsing attached a `#:` comment from the end of a code line as
      # this object's docstring; it is a type, not documentation.
      docstring = nil
    elsif docstring
      lines = docstring.split("\n")
      raw_lines = raw_comment_lines(stmt, lines.length)
      doc_lines = []
      current_rbs = nil
      lines.each_with_index do |line, idx|
        raw = raw_lines ? raw_lines[idx] : nil
        if (raw.nil? || raw =~ /\A\s*#:(?:\s|\z)/) && line =~ COLON_LINE
          current_rbs = [$1.to_s.strip]
          @inline_rbs_method_types << current_rbs
        elsif current_rbs && (raw.nil? || raw =~ /\A\s*#\|/) && line =~ CONTINUATION_LINE
          body = $1.strip
          if body.start_with?('|') && rbs_bracket_depth(current_rbs) == 0 &&
             (alt = body.sub(/\A\|\s*/, '')) =~ METHOD_TYPE_START
            current_rbs = [alt]
            @inline_rbs_method_types << current_rbs
          else
            current_rbs << body
          end
        else
          current_rbs = nil
          doc_lines << line
        end
      end
      @inline_rbs_method_types = @inline_rbs_method_types.
        map {|parts| join_rbs_parts(parts) }.
        grep(METHOD_TYPE_START)
      docstring = doc_lines.join("\n")
    end
    super(object, docstring, stmt)
  end

  private

  # Adds tags to +obj+ from the `@rbs` and `#:` comments above its
  # definition and a `#:` comment at the end of its `def` line.
  def apply_inline_rbs_method(obj)
    sigs = @inline_rbs_method_types || []
    used = obj.tags(:rbs).select do |tag|
      if tag.text =~ METHOD_TYPE_START
        sigs += tag.text.split(/\n\s*(?=\|)/).map {|sig| sig.sub(/\A\|/, '').strip }
      elsif tag.text =~ PARAM_ANNOTATION
        apply_param_annotation(obj, $1, $2, $3, $4)
      end
    end
    obj.docstring.delete_tag_if {|tag| used.include?(tag) }

    return_rbs = trailing_rbs_type(signature_end)
    add_rbs_return_tag(obj, '', return_rbs) if return_rbs
    apply_signature_tags(obj, obj.name, sigs, inline_param_names(obj))

    # As for RBS files, let the method handler document a constructor
    # returning void as returning an instance of its class.
    obj.docstring.delete_tags(:return) if obj.constructor? && obj.tags(:return).map(&:types) == [['void']]
  end

  # Adds the tags for one doc-style `@rbs` annotation.
  #
  # @return [Boolean] whether the annotation was understood
  def apply_param_annotation(obj, prefix, name, rbs, text)
    text ||= ''
    return add_rbs_return_tag(obj, text, rbs) if prefix.nil? && name == 'return'

    if prefix == '&'
      add_yield_tags(obj, parse_block_type(rbs.sub(/\A\?\s*/, '').sub(/\A\^/, '')))
      obj.tag(:yield).text = text if obj.tag(:yield).text.to_s.empty?
      return true
    end

    param = find_parameter(obj, prefix, name)
    return false unless param

    name = param.sub(/\A\*+/, '').chomp(':')
    rbs = "Array[#{rbs}]" if prefix == '*'
    rbs = "Hash[Symbol, #{rbs}]" if prefix == '**'
    return true if name.empty?

    explicit = obj.tags(:param).find {|t| t.name == name }
    if explicit
      # Keep the explicit YARD types for documentation, with the RBS for
      # tools that read it
      explicit.rbs ||= rbs
    else
      obj.add_tag rbs_tag(:param, text, rbs, name)
    end
    true
  end

  # Finds the parameter of +obj+ that an `@rbs` annotation names. A `*`
  # or `**` annotation with no name matches that kind of parameter.
  #
  # @return [String, nil] the parameter as {CodeObjects::MethodObject#parameters}
  #   lists it, such as "name", "name:" or "*rest"
  def find_parameter(obj, prefix, name)
    obj.parameters.map(&:first).find do |param|
      next false unless param[/\A\*{1,2}/] == prefix
      name.empty? || param.sub(/\A\*+/, '').chomp(':') == name
    end
  end

  # Adds a @return tag from an RBS type unless +obj+ has one.
  def add_rbs_return_tag(obj, text, rbs)
    explicit = obj.tag(:return)
    if explicit
      explicit.rbs ||= rbs
    else
      obj.add_tag rbs_tag(:return, text, rbs)
    end
    true
  end

  # The names of the positional parameters of +obj+, in order, to name
  # the unnamed parameters of an inline RBS method type.
  def inline_param_names(obj)
    obj.parameters.map(&:first).
      reject {|param| param.end_with?(':') || param.start_with?('&') }.
      map {|param| param.sub(/\A\*+/, '') }
  end

  # The index in the file of the end of the `def` line, or of the closing
  # parenthesis of parameters that span several lines.
  def signature_end
    params = statement.type == :defs ? statement[3] : statement[1]
    params && params.type == :paren ? params.source_range.last : statement.source_range.first
  end

  def raw_comment_lines(stmt, line_count)
    return nil unless stmt && stmt.respond_to?(:comments_range) && stmt.respond_to?(:full_source)
    range = stmt.comments_range
    return nil unless range
    lines = stmt.full_source.lines.to_a[(range.first - 1)..(range.last - 1)]
    lines && lines.length == line_count ? lines : nil
  end

  def join_rbs_parts(parts)
    result = String.new('')
    parts.each do |part|
      next if part.empty?
      unless result.empty? || result.end_with?('(', '[') || part.start_with?(')', ']', ',')
        result << ' '
      end
      result << part
    end
    result
  end

  def rbs_bracket_depth(parts)
    depth = 0
    parts.each do |part|
      part.each_char do |c|
        case c
        when '(', '[', '{' then depth += 1
        when ')', ']', '}' then depth -= 1
        end
      end
    end
    depth
  end

  # Whether the docstring of +stmt+ comes from a comment at the end of a
  # line of code, rather than from comment lines above +stmt+.
  def trailing_comment?(stmt)
    range = stmt.comments_range
    return false unless range && stmt.respond_to?(:full_source)
    line = stmt.full_source.lines.to_a[range.first - 1]
    line ? line !~ /\A\s*#/ : false
  end

  # The RBS type in a `#:` comment at the end of the source line holding
  # character +index+ of the file.
  #
  # @return [String, nil]
  def trailing_rbs_type(index)
    source = statement.full_source
    start = source.rindex("\n", index)
    line_start = start ? start + 1 : 0
    line_end = source.index("\n", index) || source.length
    return nil unless source[line_start...line_end].include?('#:')

    # Lex from the start of the statement: older Rubies stop lexing a
    # line on its own at an unmatched bracket, such as the `)` closing
    # parameters that span several lines.
    first = source.rindex("\n", statement.source_range.first)
    code = source[(first ? first + 1 : 0)...line_end]
    last_line = code.count("\n") + 1
    comment = Ripper.lex(code).reverse.find {|token| token[1] == :on_comment && token[0][0] == last_line }
    comment && comment[2] =~ /\A#:\s+(.*?)\s*\z/ ? $1 : nil
  end
end
