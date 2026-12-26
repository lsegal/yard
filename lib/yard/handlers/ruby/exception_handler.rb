# frozen_string_literal: true
# Handles 'raise' calls inside methods
class YARD::Handlers::Ruby::ExceptionHandler < YARD::Handlers::Ruby::Base
  handles method_call(:raise)

  process do
    return unless owner.is_a?(MethodObject) # Only methods yield
    return if [:command_call, :call].include? statement.type
    return if owner.has_tag?(:raise)

    klass = nil
    if statement.call?
      node = statement.parameters(false).first
      # `raise new(...)` in a class method has no class name to document
      node = node.namespace if node && node.call? && node.method_name(true) == :new
      klass = node.source if node && constant?(node)
    end

    owner.add_tag YARD::Tags::Tag.new(:raise, '', klass) if klass
  end

  private

  def constant?(node)
    node.type == :const_path_ref || (node.ref? && node.first.type == :const)
  end
end
