# frozen_string_literal: true
# Handles RBS method definitions (def name: signature).
#
# Creates a {YARD::CodeObjects::MethodObject} for each declaration
# and infers @param, @return, @yield, and @yieldparam tags from the
# RBS type signature when those tags are absent from the docstring.
class YARD::Handlers::RBS::MethodHandler < YARD::Handlers::RBS::Base
  include YARD::Handlers::RBS::SignatureTagMethods

  handles :method_def

  process do
    obj = register MethodObject.new(namespace, statement.name, statement.scope || :instance)
    obj.visibility = statement.visibility if statement.visibility
    apply_signature_tags(obj, statement.name, statement.signatures)
    # Copy the tags to the private instance method of a `self?.` method too.
    register_module_function(obj)

    # For initialize, ensure the return type is the class, not void.
    if statement.name == 'initialize'
      ret_tags = obj.tags(:return)
      if ret_tags.none? || (ret_tags.length == 1 && ret_tags.first.types == ['void'])
        obj.docstring.delete_tags(:return)
        obj.add_tag YARD::Tags::Tag.new(:return, "a new instance of #{namespace.name}",
                                        [namespace.name.to_s])
      end
    end
  end

  # RBS type names that YARD spells differently.
  KEYWORD_TYPES = {'bool' => 'Boolean', 'untyped' => 'Object', 'top' => 'Object'}.freeze

  # Convert an RBS type string to an array of YARD type strings.
  #
  # Types with no exact YARD form get the closest one: a record becomes a
  # Hash with a key/value pair per field, and a proc type becomes Proc.
  #
  # @param rbs [String] e.g. "String | Integer", "Array[String]", "bool"
  # @return [Array<String>] e.g. ["String", "Integer"], ["Array<String>"],
  #   ["Boolean"]
  def self.rbs_type_to_yard_types(rbs)
    rbs = rbs.strip

    # Strip outer parentheses: `(String | Integer)` → recurse on inner.
    return rbs_type_to_yard_types(rbs[1..-2]) if wrapped_in?(rbs, '(', ')')

    alternatives = split_on(rbs, '|')
    if alternatives.size > 1
      return alternatives.map {|t| rbs_type_to_yard_types(t) }.flatten
    end

    conjuncts = split_on(rbs, '&')
    if conjuncts.size > 1
      return [conjuncts.map {|t| yard_group(rbs_type_to_yard_types(t)) }.join(' & ')]
    end

    # `Type?` is shorthand for `Type | nil` when the ? is outermost.
    if !rbs.start_with?('^') && rbs =~ /\A(.+)\?\z/ && bracket_depth($1) == 0
      return rbs_type_to_yard_types($1) + ['nil']
    end

    [rbs_single_type_to_yard(rbs)]
  end

  private

  # Convert an RBS type with no top-level union or intersection.
  def self.rbs_single_type_to_yard(rbs)
    return 'Proc' if rbs.start_with?('^')
    return rbs_record_to_yard(rbs[1..-2]) if wrapped_in?(rbs, '{', '}')
    if wrapped_in?(rbs, '[', ']')
      slots = split_on(rbs[1..-2], ',')
      return slots.empty? ? 'Array' : "Array(#{rbs_types_to_yard(slots, ' | ').join(', ')})"
    end
    return "Class<#{rbs_type_to_yard_types($1).join(', ')}>" if rbs =~ /\Asingleton\((.+)\)\z/m

    name = rbs[/\A[^\[]+/]
    if name && wrapped_in?(rbs[name.length..-1], '[', ']')
      return rbs_generic_to_yard(name.strip, split_on(rbs[name.length + 1..-2], ','))
    end

    KEYWORD_TYPES.fetch(rbs, rbs)
  end

  # Convert an RBS generic type such as `Hash[Symbol, String]`.
  def self.rbs_generic_to_yard(name, args)
    if args.size == 1
      "#{name}<#{rbs_type_to_yard_types(args.first).join(', ')}>"
    elsif args.size == 2 && name.sub(/\A::/, '') == 'Hash'
      keys, values = rbs_types_to_yard(args, ', ')
      "#{name}{#{keys} => #{values}}"
    else
      "#{name}<#{rbs_types_to_yard(args, ' | ').join(', ')}>"
    end
  end

  # Convert the fields of an RBS record type, such as
  # `name: String, "id" => Integer`, to a Hash with one key/value pair
  # per field.
  def self.rbs_record_to_yard(fields)
    pairs = split_on(fields, ',').map do |field|
      field = field.sub(/\A\?\s*/, '')
      if field =~ /\A(\w+[?!]?):\s*(.+)\z/m
        ":#{$1} => #{rbs_type_to_yard_types($2).join(', ')}"
      elsif field =~ /\A(.+?)\s*=>\s*(.+)\z/m
        "#{$1} => #{rbs_type_to_yard_types($2).join(', ')}"
      end
    end
    pairs.compact.empty? ? 'Hash' : "Hash{#{pairs.compact.join('; ')}}"
  end

  # Convert each RBS type in +types+, joining a union's members with +sep+.
  def self.rbs_types_to_yard(types, sep)
    types.map {|t| rbs_type_to_yard_types(t).join(sep) }
  end

  # Group a union so it can be one side of an intersection.
  def self.yard_group(types)
    types.size == 1 ? types.first : "[#{types.join(' | ')}]"
  end

  # Whether +str+ is one bracketed group, such as `(A | B)` but not
  # `(A) | (B)`.
  def self.wrapped_in?(str, open, close)
    return false unless str.start_with?(open) && str.end_with?(close)
    depth = 0
    str.each_char.with_index do |c, i|
      case c
      when '(', '[', '{' then depth += 1
      when ')', ']', '}' then depth -= 1
      end
      return i == str.length - 1 if depth == 0
    end
    false
  end

  # Split +str+ on each +sep+ that is not inside brackets.
  def self.split_on(str, sep)
    depth = 0
    parts = []
    cur   = String.new('')
    str.each_char do |c|
      case c
      when '(', '[', '{'
        depth += 1
        cur << c
      when ')', ']', '}'
        depth -= 1
        cur << c
      when sep
        if depth == 0
          parts << cur.strip
          cur = String.new('')
        else
          cur << c
        end
      else
        cur << c
      end
    end
    parts << cur.strip unless cur.strip.empty?
    parts
  end

  # Return the bracket depth of the full string (should be 0 for well-formed types).
  def self.bracket_depth(str)
    depth = 0
    str.each_char do |c|
      case c
      when '(', '[', '{' then depth += 1
      when ')', ']', '}' then depth -= 1
      end
    end
    depth
  end
end
