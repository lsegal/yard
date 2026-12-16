# frozen_string_literal: true
# Builds @param, @return, @yield, @yieldparam, @yieldreturn and @overload
# tags from RBS method types.
module YARD::Handlers::RBS::SignatureTagMethods
  private

  # Apply tags from all overload signatures to the method object.
  #
  # @param param_names [Array<String>] names for the unnamed positional
  #   parameters of each signature, in order
  def apply_signature_tags(obj, meth_name, sigs, param_names = [])
    return if sigs.nil? || sigs.empty?

    if sigs.length == 1
      # Single signature: add @param and @return directly.
      add_param_return_tags(obj, sigs.first, param_names)
    else
      # Multiple signatures: add @overload tags.
      sigs.each { |sig| add_overload_tag(obj, meth_name, sig, param_names) }
    end
  end

  # Add @param / @return / @yield / @yieldparam from a single overload sig.
  def add_param_return_tags(obj, sig, param_names = [])
    parsed = parse_function_type(sig, param_names)

    parsed[:params].each do |p|
      next if p[:block]  # block param handled via @yield below
      tag_name = p[:name] ? p[:name].to_s : nil
      next if tag_name && obj.tags(:param).any? { |t| t.name == tag_name }
      obj.add_tag rbs_tag(:param, '', p[:rbs], tag_name)
    end

    if (blk = parsed[:block_param])
      add_yield_tags(obj, blk)
    end

    unless obj.has_tag?(:return)
      obj.add_tag rbs_tag(:return, '', parsed[:return_rbs])
    end
  end

  # Add an @overload tag for one signature overload.
  def add_overload_tag(obj, meth_name, sig, param_names = [])
    parsed     = parse_function_type(sig, param_names)
    param_sigs = parsed[:params].reject { |p| p[:block] }.map.with_index do |p, idx|
      p[:name] || "arg#{idx}"
    end

    # Build the overload tag text:  signature line + nested @param/@return lines.
    lines = ["#{meth_name}(#{param_sigs.join(', ')})"]
    parsed[:params].reject { |p| p[:block] }.each_with_index do |p, idx|
      pname = p[:name] || "arg#{idx}"
      lines << "  @param #{pname} [#{p[:types].join(', ')}]"
    end

    if (blk = parsed[:block_param])
      add_yield_tags(obj, blk)
    end

    lines << "  @return [#{parsed[:return_types].join(', ')}]"
    overload = YARD::Tags::OverloadTag.new(:overload, lines.join("\n"))
    keep_rbs(overload, sig)
    parsed[:params].reject { |p| p[:block] }.each_with_index do |p, idx|
      pname = p[:name] || "arg#{idx}"
      keep_rbs(overload.tags(:param).find { |t| t.name == pname }, p[:rbs])
    end
    keep_rbs(overload.tag(:return), parsed[:return_rbs])
    obj.add_tag overload
  end

  # Add @yield and @yieldparam tags from a parsed block type.
  def add_yield_tags(obj, blk)
    return if obj.has_tag?(:yield) && obj.has_tag?(:yieldparam)
    obj.add_tag YARD::Tags::Tag.new(:yield, '') unless obj.has_tag?(:yield)
    blk[:params].each_with_index do |p, idx|
      pname = p[:name] || "arg#{idx}"
      next if obj.tags(:yieldparam).any? { |t| t.name == pname }
      obj.add_tag rbs_tag(:yieldparam, '', p[:rbs], pname)
    end
    unless obj.has_tag?(:yieldreturn)
      obj.add_tag rbs_tag(:yieldreturn, '', blk[:return_type] || 'void')
    end
  end

  # Give the +tag_name+ tag named +tag_param_name+ the types of the RBS type
  # +rbs_type+, adding the tag if it is missing.
  def apply_tag_types(obj, tag_name, rbs_type, tag_param_name = nil)
    return unless rbs_type

    tag = obj.tags(tag_name).find do |existing_tag|
      existing_tag.name == tag_param_name
    end

    if tag
      return if tag.types
      tag.types = YARD::Handlers::RBS::MethodHandler.rbs_type_to_yard_types(rbs_type)
      keep_rbs(tag, rbs_type)
    else
      obj.add_tag rbs_tag(tag_name, '', rbs_type, tag_param_name)
    end
  end

  # Build a tag whose types are converted from the RBS type +rbs+.
  def rbs_tag(tag_name, text, rbs, name = nil)
    types = YARD::Handlers::RBS::MethodHandler.rbs_type_to_yard_types(rbs)
    keep_rbs(YARD::Tags::Tag.new(tag_name, text, types, name), rbs)
  end

  # Store +rbs+ on +tag+ when it reads differently from the tag's types.
  def keep_rbs(tag, rbs)
    return tag unless tag
    rbs = rbs.strip
    tag.rbs = rbs unless tag.types == [rbs]
    tag
  end

  # Parse a single RBS function type string (one overload) into its components.
  #
  # @param sig [String] e.g. "(String name, Integer age) -> String"
  # @param param_names [Array<String>] names for the unnamed positional
  #   parameters, in order
  # @return [Hash] { :params => [...], :block_param => Hash|nil, :return_types => [...],
  #   :return_rbs => String }
  def parse_function_type(sig, param_names = [])
    sig = sig.strip
    if sig.empty?
      return { :params => [], :block_param => nil, :return_types => ['void'], :return_rbs => 'void' }
    end

    remaining = sig
    params = []
    block_param = nil

    # Skip method type parameters: leading `[...]`.
    if remaining.start_with?('[')
      close = find_matching(remaining, 0, '[', ']')
      raise YARD::Parser::UndocumentableError, "malformed signature (unclosed '['): #{sig}" if close.nil?
      remaining = remaining[close + 1..-1].lstrip
    end

    # 1. Extract positional/keyword params: leading `(...)`.
    if remaining.start_with?('(')
      close = find_matching(remaining, 0, '(', ')')
      raise YARD::Parser::UndocumentableError, "malformed signature (unclosed '('): #{sig}" if close.nil?
      params_str = remaining[1...close]
      remaining  = remaining[close + 1..-1].lstrip
      params  = parse_params_list(params_str)
      params.reject { |p| p[:block] || p[:name].to_s.end_with?(':') }.zip(param_names) do |p, name|
        p[:name] ||= name
      end
    end

    # 2. Extract block type: `{ ... }`, or an optional block `?{ ... }`.
    remaining = remaining.sub(/\A\?\s*(?=\{)/, '')
    if remaining.start_with?('{')
      close = find_matching(remaining, 0, '{', '}')
      raise YARD::Parser::UndocumentableError, "malformed signature (unclosed '{'): #{sig}" if close.nil?
      block_inner  = remaining[1...close]
      remaining    = remaining[close + 1..-1].lstrip
      block_param  = parse_block_type(block_inner)
    end

    # 3. Return type after `->`.
    return_rbs = remaining =~ /\A->\s*(.*)\z/ ? $1.strip : 'void'
    return_types = YARD::Handlers::RBS::MethodHandler.rbs_type_to_yard_types(return_rbs)

    { :params => params, :block_param => block_param, :return_types => return_types,
      :return_rbs => return_rbs }
  end

  # Parse a comma-separated parameter list (content inside outer parens).
  def parse_params_list(str)
    str = str.strip
    return [] if str.empty?

    split_by_comma(str).map { |p| parse_single_param(p.strip) }.compact
  end

  # Parse one parameter from an RBS param list.
  def parse_single_param(param)
    return nil if param.empty?

    optional = false
    rest     = false

    # Optional marker `?`.
    if param.start_with?('?') && !param.start_with?('?(')
      optional = true
      param    = param[1..-1].lstrip
    end

    # Double-splat `**` (rest keyword).
    if param.start_with?('**')
      rest  = true
      param = param[2..-1].lstrip
    # Single-splat `*` (rest positional).
    elsif param.start_with?('*') && !param.start_with?('*)')
      rest  = true
      param = param[1..-1].lstrip
    end

    # Block-type proc: `^(...)`.
    if param.start_with?('^')
      return { :name => nil, :types => [param], :optional => false, :rest => false, :block => true }
    end

    # Keyword parameter: `name: Type` or `?name: Type`.
    if param =~ /\A([a-z_]\w*)\s*:\s*(.*)\z/ && !rest
      kw_name = $1
      kw_type = $2.strip
      return { :name => "#{kw_name}:", :types => YARD::Handlers::RBS::MethodHandler.rbs_type_to_yard_types(kw_type),
               :rbs => kw_type, :optional => optional, :rest => false }
    end

    # Positional: `Type [param_name]`.
    type_str, param_name = extract_type_and_name(param)
    { :name => param_name, :types => YARD::Handlers::RBS::MethodHandler.rbs_type_to_yard_types(type_str),
      :rbs => type_str, :optional => optional, :rest => rest }
  end

  # Split a type+name string like "Array[String] names" into ["Array[String]", "names"].
  # The name is the trailing lowercase identifier (if any).
  def extract_type_and_name(str)
    str = str.strip
    if str =~ /\A(.*\S)\s+([a-z_]\w*)\z/m
      type_part = $1.strip
      name_part = $2
      # Exclude RBS type keywords from being mistaken for names.
      unless %w[void untyped nil bool top bottom self instance class].include?(name_part)
        return [type_part, name_part] unless type_part.empty?
      end
    end
    [str, nil]
  end

  # Parse the inside of a `{ ... }` block type, e.g. "(Integer) -> String".
  def parse_block_type(inner)
    inner = inner.strip
    params = []
    ret    = nil

    if inner.start_with?('(')
      close  = find_matching(inner, 0, '(', ')')
      raise YARD::Parser::UndocumentableError, "malformed block type (unclosed '('): #{inner}" if close.nil?
      params = parse_params_list(inner[1...close])
      rest   = inner[close + 1..-1].lstrip
    else
      rest = inner
    end

    ret = $1.strip if rest =~ /\A->\s*(.*)\z/
    { :params => params, :return_type => ret }
  end

  # Find the index of the matching close bracket starting from +start+.
  # @return [nil] if no matching bracket is found (malformed input).
  def find_matching(str, start, open, close)
    depth = 0
    (start...str.length).each do |i|
      case str[i]
      when open  then depth += 1
      when close
        depth -= 1
        return i if depth == 0
      end
    end
    nil
  end

  # Split +str+ on commas that are not inside brackets.
  def split_by_comma(str)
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
      when ','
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
end
