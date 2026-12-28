# frozen_string_literal: true
require File.dirname(__FILE__) + '/spec_helper'

RSpec.describe YARD::Handlers::Ruby::InlineRBSHandlerMethods do
  before { Registry.clear }

  def tag_data(tag)
    [tag.tag_name, tag.name, tag.types, tag.rbs, tag.text]
  end

  describe "doc-style @rbs annotations" do
    it "adds a @param tag from `@rbs name: Type`" do
      YARD.parse_string <<-RUBY
        class A
          # @rbs name: String
          def greet(name) end
        end
      RUBY
      expect(tag_data(Registry.at('A#greet').tag(:param))).to eq ['param', 'name', ['String'], nil, '']
    end

    it "uses the text after `--` as the tag text" do
      YARD.parse_string <<-RUBY
        class A
          # @rbs name: String -- the name to greet
          # @rbs return: String -- a greeting
          def greet(name) end
        end
      RUBY
      obj = Registry.at('A#greet')
      expect(obj.tag(:param).text).to eq 'the name to greet'
      expect(tag_data(obj.tag(:return))).to eq ['return', nil, ['String'], nil, 'a greeting']
    end

    it "adds a @param tag for a keyword parameter" do
      YARD.parse_string <<-RUBY
        class A
          # @rbs a: Integer
          # @rbs b: bool
          def add(a:, b: false) end
        end
      RUBY
      expect(Registry.at('A#add').tags(:param).map {|t| [t.name, t.types] }).to eq [
        ['a', ['Integer']], ['b', ['Boolean']]
      ]
    end

    it "types `*a: T` as an Array and `**b: T` as a Hash" do
      YARD.parse_string <<-RUBY
        class A
          # @rbs *a: String
          # @rbs **b: bool
          def foo(*a, **b) end
        end
      RUBY
      expect(Registry.at('A#foo').tags(:param).map {|t| tag_data(t) }).to eq [
        ['param', 'a', ['Array<String>'], 'Array[String]', ''],
        ['param', 'b', ['Hash{Symbol => Boolean}'], 'Hash[Symbol, bool]', '']
      ]
    end

    it "matches nameless `*:` and `**:` to the splat parameters" do
      YARD.parse_string <<-RUBY
        class A
          # @rbs *: String
          # @rbs **: Integer
          def foo(*rest, **opts) end
        end
      RUBY
      expect(Registry.at('A#foo').tags(:param).map {|t| [t.name, t.types] }).to eq [
        ['rest', ['Array<String>']], ['opts', ['Hash{Symbol => Integer}']]
      ]
    end

    it "adds @yield tags from `&block: T`" do
      YARD.parse_string <<-RUBY
        class A
          # @rbs &block: (String item) -> bool -- called for each item
          def each(&block) end
        end
      RUBY
      obj = Registry.at('A#each')
      expect(obj.tag(:yield).text).to eq 'called for each item'
      expect(tag_data(obj.tag(:yieldparam))).to eq ['yieldparam', 'item', ['String'], nil, '']
      expect(tag_data(obj.tag(:yieldreturn))).to eq ['yieldreturn', nil, ['Boolean'], 'bool', '']
      expect(obj.tags(:param)).to be_empty
    end

    it "adds @yield tags from a nameless or optional block annotation" do
      YARD.parse_string <<-RUBY
        class A
          # @rbs &: (Integer) -> void
          def each(&block) end

          # @rbs &block: ? () -> untyped
          def maybe(&block) end
        end
      RUBY
      expect(Registry.at('A#each').tag(:yieldparam).types).to eq ['Integer']
      expect(Registry.at('A#maybe').tag(:yieldreturn).types).to eq ['Object']
    end

    it "keeps explicit YARD types and adds the annotations' RBS to them" do
      YARD.parse_string <<-RUBY
        class A
          # @param name [Symbol] explicit
          # @return [Symbol]
          # @rbs name: String
          # @rbs return: String
          def greet(name) end
        end
      RUBY
      obj = Registry.at('A#greet')
      expect(obj.tags(:param).map {|t| tag_data(t) }).to eq [['param', 'name', ['Symbol'], 'String', 'explicit']]
      expect(obj.tags(:return).map {|t| [t.types, t.rbs] }).to eq [[['Symbol'], 'String']]
    end

    it "keeps the raw RBS of a type YARD writes differently" do
      YARD.parse_string <<-RUBY
        class A
          # @param resource [String]
          # @rbs task_hash: { "unwrapped" => Hash[String, untyped] }
          def unwrap(task_hash, resource); end
        end
      RUBY
      expect(Registry.at('A#unwrap').tags(:param).map {|t| tag_data(t) }).to eq [
        ['param', 'resource', ['String'], nil, ''],
        ['param', 'task_hash', ['Hash{"unwrapped" => Hash{String => Object}}'],
         '{ "unwrapped" => Hash[String, untyped] }', '']
      ]
    end

    it "logs no unknown tag warnings and leaves no @rbs tags it used" do
      expect(log).not_to receive(:warn)
      YARD.parse_string <<-RUBY
        class A
          # Greets.
          # @rbs name: String
          def greet(name) end
        end
      RUBY
      obj = Registry.at('A#greet')
      expect(obj.docstring).to eq 'Greets.'
      expect(obj.tags(:rbs)).to be_empty
    end
  end

  describe "method type annotations" do
    it "adds tags from a `#:` method type, naming parameters from the def" do
      YARD.parse_string <<-RUBY
        class A
          # Adds.
          #: (Integer, ?Integer) -> Array[Integer]
          def add(x, y = 1) end
        end
      RUBY
      obj = Registry.at('A#add')
      expect(obj.docstring).to eq 'Adds.'
      expect(obj.tags(:param).map {|t| [t.name, t.types] }).to eq [['x', ['Integer']], ['y', ['Integer']]]
      expect(tag_data(obj.tag(:return))).to eq ['return', nil, ['Array<Integer>'], 'Array[Integer]', '']
    end

    it "adds an @overload tag for each `#:` line" do
      YARD.parse_string <<-RUBY
        class A
          #: (Integer, Integer) -> Integer
          #: (Float, Float) -> Float
          def add(x, y) end
        end
      RUBY
      overloads = Registry.at('A#add').tags(:overload)
      expect(overloads.map(&:rbs)).to eq ['(Integer, Integer) -> Integer', '(Float, Float) -> Float']
      expect(overloads.last.tags(:param).map {|t| [t.name, t.types] }).to eq [['x', ['Float']], ['y', ['Float']]]
    end

    it "adds @overload tags from `@rbs` with `|` continuation lines" do
      YARD.parse_string <<-RUBY
        class A
          # @rbs (Integer) -> Integer
          #    | (Array[Integer]) -> Array[Integer]
          def double(n) end
        end
      RUBY
      overloads = Registry.at('A#double').tags(:overload)
      expect(overloads.map(&:rbs)).to eq ['(Integer) -> Integer', '(Array[Integer]) -> Array[Integer]']
      expect(tag_data(overloads.last.tag(:return)).first(4)).to eq ['return', nil, ['Array<Integer>'], 'Array[Integer]']
    end

    it "adds @yield tags from a method type's block" do
      YARD.parse_string <<-RUBY
        class A
          #: () { (String) -> void } -> void
          def each; end
        end
      RUBY
      obj = Registry.at('A#each')
      expect(obj.tag(:yieldparam).types).to eq ['String']
      expect(obj.tag(:return).types).to eq ['void']
    end

    it "documents a constructor returning void as returning an instance" do
      YARD.parse_string <<-RUBY
        class A
          #: (String) -> void
          def initialize(name) end
        end
      RUBY
      expect(Registry.at('A#initialize').tag(:return).types).to eq ['A']
    end

    it "joins `#|` continuation lines onto the preceding `#:` method type" do
      expect(log).not_to receive(:warn)
      YARD.parse_string <<-RUBY
        class A
          # Sends a request.
          # @param path the request path
          #: (
          #|   String | Symbol path,
          #|   ?headers: Hash[Symbol, String]?
          #| ) {
          #|   (String env) -> Array[untyped]
          #| } -> void
          def put(path, headers: nil, &block) end
        end
      RUBY
      obj = Registry.at('A#put')
      expect(obj.docstring).to eq 'Sends a request.'
      expect(obj.tags(:param).map {|t| [t.name, t.types, t.text] }).to eq [
        ['path', nil, 'the request path'],
        ['headers:', ['Hash{Symbol => String}', 'nil'], '']
      ]
      expect(obj.tag(:yieldparam).name).to eq 'env'
      expect(obj.tag(:yieldparam).types).to eq ['String']
      expect(obj.tag(:yieldreturn).types).to eq ['Array<Object>']
      expect(obj.tag(:return).types).to eq ['void']
    end

    it "supports multiple multiline `#:` overloads and compact `#|` lines" do
      expect(log).not_to receive(:warn)
      YARD.parse_string <<-RUBY
        class A
          #:
          #| (Integer x) -> Integer
          #: (
          #|   String x
          #|) -> String
          def convert(x) end
        end
      RUBY
      overloads = Registry.at('A#convert').tags(:overload)
      expect(overloads.map(&:rbs)).to eq [
        '(Integer x) -> Integer',
        '(String x) -> String'
      ]
    end

    it "splits top-level `#| |` overloads while keeping multiline union types intact" do
      expect(log).not_to receive(:warn)
      YARD.parse_string <<-RUBY
        class A
          #: (Integer x) -> Integer
          #| | (
          #|   String
          #|   | Symbol x
          #| ) -> String
          #|   | Symbol
          def parse(x) end
        end
      RUBY
      overloads = Registry.at('A#parse').tags(:overload)
      expect(overloads.map(&:rbs)).to eq [
        '(Integer x) -> Integer',
        '(String | Symbol x) -> String | Symbol'
      ]
      expect(overloads.last.tag(:return).types).to eq ['String', 'Symbol']
    end

    it "keeps `|` lines in normal documentation comments even right after `#:`" do
      expect(log).not_to receive(:warn)
      YARD.parse_string <<-RUBY
        class A
          #: (String x) -> void
          # | Col1 | Col2 |
          # | ---- | ---- |
          def table(x); end
        end
      RUBY
      obj = Registry.at('A#table')
      expect(obj.docstring).to eq "| Col1 | Col2 |\n| ---- | ---- |"
      expect(obj.tag(:param).types).to eq ['String']
    end
  end

  describe "trailing `#:` annotations" do
    it "adds a @return tag from the end of a def line" do
      YARD.parse_string <<-RUBY
        class A
          def count #: Array[Integer]
          end

          # Doubles.
          def double(x) #: Integer
          end
        end
      RUBY
      expect(Registry.at('A#count').docstring).to eq ''
      expect(tag_data(Registry.at('A#count').tag(:return))).to eq ['return', nil, ['Array<Integer>'], 'Array[Integer]', '']
      expect(Registry.at('A#double').docstring).to eq 'Doubles.'
      expect(Registry.at('A#double').tag(:return).types).to eq ['Integer']
    end

    it "adds a @return tag after parameters that span several lines" do
      YARD.parse_string <<-RUBY
        class A
          def div(x,
                  y) #: Float
          end

          def sum(
            x
          ) #: Integer
            x # : Ignored
          end

          def self.max(x,
                       y) #: String
          end
        end
      RUBY
      expect(Registry.at('A#div').tag(:return).types).to eq ['Float']
      expect(Registry.at('A#sum').tag(:return).types).to eq ['Integer']
      expect(Registry.at('A.max').tag(:return).types).to eq ['String']
    end

    if RUBY_VERSION >= '3.0'
      it "adds a @return tag from the end of an endless def" do
        YARD.parse_string <<-RUBY
          class A
            def double(x) = x * 2 #: Integer
          end
        RUBY
        expect(Registry.at('A#double').tag(:return).types).to eq ['Integer']
      end
    end

    it "types attributes" do
      YARD.parse_string <<-RUBY
        class A
          # The name.
          attr_reader :name #: String
          attr_accessor :email, :phone #: String?
        end
      RUBY
      expect(Registry.at('A#name').docstring).to eq 'The name.'
      expect(Registry.at('A#name').tag(:return).types).to eq ['String']
      expect(Registry.at('A#email').docstring).to eq 'Returns the value of attribute email.'
      expect(tag_data(Registry.at('A#phone').tag(:return))).to eq ['return', nil, ['String', 'nil'], 'String?', '']
      expect(tag_data(Registry.at('A#email=').tag(:param)).first(4)).to eq ['param', 'value', ['String', 'nil'], 'String?']
    end

    it "types constants" do
      YARD.parse_string <<-RUBY
        class A
          # The maximum.
          MAX = {:a => 1} #: Hash[Symbol, Integer]
          MIN = 1 #: Integer
        end
      RUBY
      expect(Registry.at('A::MAX').docstring).to eq 'The maximum.'
      expect(tag_data(Registry.at('A::MAX').tag(:return))).to eq ['return', nil, ['Hash{Symbol => Integer}'], 'Hash[Symbol, Integer]', '']
      expect(Registry.at('A::MIN').docstring).to eq ''
      expect(Registry.at('A::MIN').tag(:return).types).to eq ['Integer']
    end

    it "adds no @return tag for a class or module alias" do
      YARD.parse_string <<-RUBY
        class A
          MyObject = Object #: class-alias
          MyKernel = kernel #: module-alias Kernel
        end
      RUBY
      expect(Registry.at('A::MyObject').tag(:return)).to be nil
      expect(Registry.at('A::MyKernel').tag(:return)).to be nil
    end

    it "keeps other trailing comments as documentation" do
      YARD.parse_string <<-RUBY
        class A
          attr_reader :name # the name
        end
      RUBY
      expect(Registry.at('A#name').docstring).to eq 'the name'
      expect(Registry.at('A#name').tag(:return)).to be nil
    end
  end
end if HAVE_RIPPER
