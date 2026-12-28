# frozen_string_literal: true
require File.dirname(__FILE__) + '/spec_helper'

RSpec.describe YARD::Handlers::RBS::MethodHandler do
  it "registers an instance method" do
    parse_rbs <<-RBS
class Foo
  def greet: () -> void
end
    RBS
    expect(Registry.at('Foo#greet')).to be_a(CodeObjects::MethodObject)
  end

  it "registers a class method" do
    parse_rbs <<-RBS
class Foo
  def self.build: () -> Foo
end
    RBS
    expect(Registry.at('Foo.build')).to be_a(CodeObjects::MethodObject)
  end

  it "adds a @return tag from the RBS signature" do
    parse_rbs <<-RBS
class Foo
  def name: () -> String
end
    RBS
    obj = Registry.at('Foo#name')
    expect(obj.tag(:return).types).to eq ['String']
  end

  it "maps void to void return type" do
    parse_rbs <<-RBS
class Foo
  def run: () -> void
end
    RBS
    expect(Registry.at('Foo#run').tag(:return).types).to eq ['void']
  end

  it "maps bool to Boolean" do
    parse_rbs <<-RBS
class Foo
  def valid?: () -> bool
end
    RBS
    expect(Registry.at('Foo#valid?').tag(:return).types).to eq ['Boolean']
  end

  it "maps untyped to Object" do
    parse_rbs <<-RBS
class Foo
  def value: () -> untyped
end
    RBS
    expect(Registry.at('Foo#value').tag(:return).types).to eq ['Object']
  end

  it "handles nullable return type (Type?)" do
    parse_rbs <<-RBS
class Foo
  def find: () -> String?
end
    RBS
    expect(Registry.at('Foo#find').tag(:return).types).to eq ['String', 'nil']
  end

  it "handles union return types" do
    parse_rbs <<-RBS
class Foo
  def id: () -> (String | Integer)
end
    RBS
    ret_types = Registry.at('Foo#id').tag(:return).types
    expect(ret_types).to include('String', 'Integer')
  end

  it "adds @param tags for positional parameters" do
    parse_rbs <<-RBS
class Foo
  def add: (Integer a, Integer b) -> Integer
end
    RBS
    obj = Registry.at('Foo#add')
    param_names = obj.tags(:param).map(&:name)
    expect(param_names).to include('a', 'b')
  end

  it "adds @param with correct types" do
    parse_rbs <<-RBS
class Foo
  def greet: (String name) -> void
end
    RBS
    param = Registry.at('Foo#greet').tags(:param).first
    expect(param.name).to eq 'name'
    expect(param.types).to eq ['String']
  end

  it "adds @overload tags for multiple signatures" do
    parse_rbs <<-RBS
class Foo
  def fetch: (Integer index) -> String
           | (String key) -> String
end
    RBS
    obj = Registry.at('Foo#fetch')
    expect(obj.tags(:overload).length).to eq 2
  end

  it "handles a signature spanning several lines" do
    parse_rbs <<-RBS
class Foo
  def greet: (
    String name, # the name
    Size: Integer
  ) -> String
  def wave: (String name)
          -> String
  def nod:
    (String name) -> String
end
    RBS
    %w(Foo#greet Foo#wave Foo#nod).each do |path|
      obj = Registry.at(path)
      expect(obj.tags(:param).first.name).to eq 'name'
      expect(obj.tags(:param).first.types).to eq ['String']
      expect(obj.tag(:return).types).to eq ['String']
    end
    expect(Registry.at('Foo::Size')).to be_nil
  end

  it "handles an overload spanning several lines" do
    parse_rbs <<-RBS
class Foo
  def fetch: (Integer index) -> String
           | (
               String key
             ) -> Symbol
end
    RBS
    overloads = Registry.at('Foo#fetch').tags(:overload)
    expect(overloads.length).to eq 2
    expect(overloads.last.tag(:return).types).to eq ['Symbol']
  end

  it "handles keyword parameters" do
    parse_rbs <<-RBS
class Foo
  def connect: (host: String, port: Integer) -> void
end
    RBS
    obj = Registry.at('Foo#connect')
    param_names = obj.tags(:param).map(&:name)
    expect(param_names).to include('host:', 'port:')
  end

  it "handles keyword parameters without space after colon" do
    parse_rbs <<-RBS
class Foo
  def connect: (host:String, port:Integer) -> void
end
    RBS
    obj = Registry.at('Foo#connect')
    param_names = obj.tags(:param).map(&:name)
    expect(param_names).to include('host:', 'port:')
  end

  it "ignores inline comments on method declarations" do
    parse_rbs <<-RBS
class Foo
  def name: () -> String # the name
end
    RBS
    expect(Registry.at('Foo#name').tag(:return).types).to eq ['String']
  end

  it "adds @yield and @yieldparam for block parameters" do
    parse_rbs <<-RBS
class Foo
  def each: () { (String item) -> void } -> void
end
    RBS
    obj = Registry.at('Foo#each')
    expect(obj).to have_tag(:yield)
    expect(obj.tags(:yieldparam).first.types).to eq ['String']
  end

  it "handles a block that takes a proc" do
    parse_rbs <<-RBS
class Foo
  def around: () { (^() -> void code) -> void } -> Integer
end
    RBS
    obj = Registry.at('Foo#around')
    expect(obj.tag(:yieldparam).name).to eq 'code'
    expect(obj.tag(:yieldparam).types).to eq ['Proc']
    expect(obj.tag(:return).types).to eq ['Integer']
  end

  it "handles proc parameters" do
    parse_rbs <<-RBS
class Foo
  def on: (String event, ^() -> void callback, ^(Integer) -> string) -> void
end
    RBS
    expect(Registry.at('Foo#on').tags(:param).map {|t| [t.name, t.types, t.rbs] }).to eq [
      ['event', ['String'], nil],
      ['callback', ['Proc'], '^() -> void'],
      [nil, ['Proc'], '^(Integer) -> string']
    ]
  end

  it "names a parameter whose type is an operator symbol" do
    parse_rbs <<-RBS
class Foo
  def on: (:| operation, :$& variable, Integer | string) -> void
end
    RBS
    expect(Registry.at('Foo#on').tags(:param).map {|t| [t.name, t.types] }).to eq [
      ['operation', [':|']], ['variable', [':$&']], [nil, ['Integer', 'string']]
    ]
  end

  it "handles methods with type parameters" do
    parse_rbs <<-RBS
class Foo
  def map: [U] (U item) -> U
end
    RBS
    obj = Registry.at('Foo#map')
    expect(obj.tag(:param).name).to eq 'item'
    expect(obj.tag(:param).types).to eq ['U']
    expect(obj.tag(:return).types).to eq ['U']
  end

  it "adds @yield and @yieldparam for an optional block" do
    parse_rbs <<-RBS
class Foo
  def each: (Integer) ?{ (Integer) -> void } -> Integer
  def each_spaced: (Integer) ? { (Integer) -> void } -> Integer
end
    RBS
    %w(Foo#each Foo#each_spaced).each do |path|
      obj = Registry.at(path)
      expect(obj).to have_tag(:yield)
      expect(obj.tags(:yieldparam).first.types).to eq ['Integer']
      expect(obj.tag(:return).types).to eq ['Integer']
    end
  end

  it "preserves docstring comments" do
    parse_rbs <<-RBS
class Foo
  # Returns a greeting string.
  def greet: () -> String
end
    RBS
    expect(Registry.at('Foo#greet').docstring).to eq 'Returns a greeting string.'
  end

  it "sets initialize return type to class name" do
    parse_rbs <<-RBS
class Foo
  def initialize: () -> void
end
    RBS
    obj = Registry.at('Foo#initialize')
    expect(obj.tag(:return).types).to eq ['Foo']
  end

  it "does not override existing @return tag from docstring" do
    parse_rbs <<-RBS
class Foo
  # @return [Bar] always Bar
  def make: () -> Foo
end
    RBS
    obj = Registry.at('Foo#make')
    expect(obj.tag(:return).types).to eq ['Bar']
  end

  it "does not raise on malformed signature with unclosed parenthesis" do
    expect do
      parse_rbs <<-RBS
class Foo
  def broken: (String name -> void
end
      RBS
    end.not_to raise_error
  end

  it "does not raise on malformed block type with unclosed brace" do
    expect do
      parse_rbs <<-RBS
class Foo
  def broken: () { (String -> void } -> void
end
      RBS
    end.not_to raise_error
  end

  describe ".rbs_type_to_yard_types" do
    subject { YARD::Handlers::RBS::MethodHandler }

    it "converts void" do
      expect(subject.rbs_type_to_yard_types('void')).to eq ['void']
    end

    it "converts bool" do
      expect(subject.rbs_type_to_yard_types('bool')).to eq ['Boolean']
    end

    it "converts untyped" do
      expect(subject.rbs_type_to_yard_types('untyped')).to eq ['Object']
    end

    it "converts nil" do
      expect(subject.rbs_type_to_yard_types('nil')).to eq ['nil']
    end

    it "converts Type?" do
      expect(subject.rbs_type_to_yard_types('String?')).to eq ['String', 'nil']
    end

    it "converts union types" do
      expect(subject.rbs_type_to_yard_types('String | Integer')).to eq ['String', 'Integer']
    end

    it "handles nested generics in union" do
      expect(subject.rbs_type_to_yard_types('Array[String] | Hash[Symbol, Integer]')).to \
        eq ['Array<String>', 'Hash{Symbol => Integer}']
    end

    {
      'Array[String]' => ['Array<String>'],
      'Array[String?]' => ['Array<String, nil>'],
      'Array[Hash[Symbol, untyped]]' => ['Array<Hash{Symbol => Object}>'],
      '::Hash[String | Symbol, bool]' => ['::Hash{String, Symbol => Boolean}'],
      'Enumerator[Integer, void]' => ['Enumerator<Integer, void>'],
      'Result[Integer | String, Error]' => ['Result<Integer | String, Error>'],
      'Array[String]?' => ['Array<String>', 'nil'],
      '(A) | (B)' => ['A', 'B'],
      '[Integer, String?]' => ['Array(Integer, String | nil)'],
      '{ "unwrapped" => Hash[String, untyped] }' => ['Hash{"unwrapped" => Hash{String => Object}}'],
      '{ name: String, ?age: Integer? }' => ['Hash{:name => String; :age => Integer, nil}'],
      '^(Integer) -> String' => ['Proc'],
      'singleton(Foo)' => ['Class<Foo>'],
      '_Each[String] & Comparable' => ['_Each<String> & Comparable'],
      '(A | B) & C' => ['[A | B] & C'],
      'top' => ['Object']
    }.each do |rbs, yard|
      it "converts #{rbs} to YARD syntax" do
        expect(subject.rbs_type_to_yard_types(rbs)).to eq yard
        expect { YARD::Tags::TypesExplainer.explain!(*yard) }.not_to raise_error
      end
    end
  end

  describe "raw RBS storage" do
    it "keeps the RBS type on a tag whose YARD types read differently" do
      parse_rbs <<-RBS
class Foo
  def names: (Hash[String, untyped] opts) -> Array[String]?
end
      RBS
      obj = Registry.at('Foo#names')
      expect(obj.tag(:param).types).to eq ['Hash{String => Object}']
      expect(obj.tag(:param).rbs).to eq 'Hash[String, untyped]'
      expect(obj.tag(:return).types).to eq ['Array<String>', 'nil']
      expect(obj.tag(:return).rbs).to eq 'Array[String]?'
    end

    it "keeps no RBS type when it reads the same in YARD" do
      parse_rbs <<-RBS
class Foo
  def name: (Integer index) -> String
end
      RBS
      obj = Registry.at('Foo#name')
      expect(obj.tag(:param).rbs).to be nil
      expect(obj.tag(:return).rbs).to be nil
    end

    it "keeps the RBS types of block parameters and block returns" do
      parse_rbs <<-RBS
class Foo
  def each: () { (Array[String] item) -> bool } -> void
end
      RBS
      obj = Registry.at('Foo#each')
      expect(obj.tag(:yieldparam).rbs).to eq 'Array[String]'
      expect(obj.tag(:yieldreturn).types).to eq ['Boolean']
      expect(obj.tag(:yieldreturn).rbs).to eq 'bool'
    end

    it "keeps the RBS method type on an @overload and its tags" do
      parse_rbs <<-RBS
class Foo
  def fetch: (Integer index) -> String
           | (Array[Integer] indexes) -> Array[String]
end
      RBS
      overload = Registry.at('Foo#fetch').tags(:overload).last
      expect(overload.rbs).to eq '(Array[Integer] indexes) -> Array[String]'
      expect(overload.tag(:param).types).to eq ['Array<Integer>']
      expect(overload.tag(:param).rbs).to eq 'Array[Integer]'
      expect(overload.tag(:return).rbs).to eq 'Array[String]'
    end
  end
end
