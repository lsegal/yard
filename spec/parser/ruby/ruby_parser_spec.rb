# frozen_string_literal: true
require 'open3'

RSpec.describe YARD::Parser::Ruby::RubyParser do
  def stmt(stmt)
    YARD::Parser::Ruby::RubyParser.new(stmt, nil).parse.root.first
  end

  def stmts(stmts)
    YARD::Parser::Ruby::RubyParser.new(stmts, nil).parse.root
  end

  def tokenize(stmt)
    YARD::Parser::Ruby::RubyParser.new(stmt, nil).parse.tokens
  end

  it "loads without redefining parser event methods" do
    _stdout, stderr, status = Open3.capture3(
      RbConfig.ruby, '-w', "-I#{YARD::ROOT}", '-e', "require 'yard'"
    )

    expect(status).to be_success
    expect(stderr).not_to include('method redefined')
  end

  describe "#parse" do
    it "gets comment line numbers" do
      s = stmt <<-eof
        # comment
        # comment
        # comment
        def method; end
      eof
      expect(s.comments).to eq "comment\ncomment\ncomment"
      expect(s.comments_range).to eq(1..3)

      s = stmt <<-eof

        # comment
        # comment
        def method; end
      eof
      expect(s.comments).to eq "comment\ncomment"
      expect(s.comments_range).to eq(2..3)

      s = stmt <<-eof
        # comment
        # comment

        def method; end
      eof
      expect(s.comments).to eq "comment\ncomment"
      expect(s.comments_range).to eq(1..2)

      s = stmt <<-eof
        # comment
        def method; end
      eof
      expect(s.comments).to eq "comment"
      expect(s.comments_range).to eq(1..1)

      s = stmt <<-eof
        def method; end # comment
      eof
      expect(s.comments).to eq "comment"
      expect(s.comments_range).to eq(1..1)
    end

    it "only looks up to two lines back for comments" do
      s = stmts <<-eof
        # comments

        # comments

        def method; end
      eof
      expect(s[1].comments).to eq "comments"

      s = stmts <<-eof
        # comments


        def method; end
      eof
      expect(s[1].comments).to eq nil

      ss = stmts <<-eof
        # comments


        def method; end

        # hello
        def method2; end
      eof
      expect(ss[1].comments).to eq nil
      expect(ss[2].comments).to eq 'hello'
    end

    it "handles block comment followed by line comment" do
      ss = stmts <<-eof
# comments1

=begin
comments2
=end
# comments3
def hello; end
eof
      expect(ss.last.comments).to eq "comments3"
    end

    it "handles block comment followed by block comment" do
      ss = stmts <<-eof
=begin
comments1
=end
=begin
comments2
=end
def hello; end
eof
      expect(ss.last.comments.strip).to eq "comments2"
    end

    it "handles 1.9 lambda syntax with args" do
      src = "->(a,b,c=1,*args,&block) { hello_world }"
      expect(stmt(src).source).to eq src
    end

    it "handles 1.9 lambda syntax" do
      src = "-> { hello_world }"
      expect(stmt(src).source).to eq src
    end

    it "handles standard lambda syntax" do
      src = "lambda { hello_world }"
      expect(stmt(src).source).to eq src
    end

    it "throws a ParserSyntaxError on invalid code" do
      expect { stmt("Foo, bar.") }.to raise_error(YARD::Parser::ParserSyntaxError)
    end

    it "handles bare hashes as method parameters" do
      src = "command :a => 1, :b => 2, :c => 3"
      expect(stmt(src).jump(:command)[1].source).to eq ":a => 1, :b => 2, :c => 3"

      src = "command a: 1, b: 2, c: 3"
      expect(stmt(src).jump(:command)[1].source).to eq "a: 1, b: 2, c: 3"
    end

    it "handles source for hash syntax" do
      src = "{ :a => 1, :b => 2, :c => 3 }"
      expect(stmt(src).jump(:hash).source).to eq "{ :a => 1, :b => 2, :c => 3 }"
    end

    it "handles an empty hash" do
      expect(stmt("{}").jump(:hash).source).to eq "{}"
    end

    it "new hash label syntax should show label without colon" do
      ast = stmt("{ a: 1 }").jump(:label)
      expect(ast[0]).to eq "a"
      expect(ast.source).to eq "a:"
    end

    it "handles begin/rescue blocks" do
      ast = stmt("begin; X; rescue => e; Y end").jump(:rescue)
      expect(ast.source).to eq "rescue => e; Y end"

      ast = stmt("begin; X; rescue A => e; Y end").jump(:rescue)
      expect(ast.source).to eq "rescue A => e; Y end"

      ast = stmt("begin; X; rescue A, B => e; Y end").jump(:rescue)
      expect(ast.source).to eq "rescue A, B => e; Y end"
    end

    it "handles method rescue blocks" do
      ast = stmt("def x; A; rescue Y; B end")
      expect(ast.source).to eq "def x; A; rescue Y; B end"
      expect(ast.jump(:rescue).source).to eq "rescue Y; B end"
    end

    it "handles defs with keywords as method name" do
      ast = stmt("# docstring\nclass A;\ndef class; end\nend")
      expect(ast.jump(:class).docstring).to eq "docstring"
      expect(ast.jump(:class).line_range).to eq(2..4)
    end

    it "handles defs with unnamed argument with default values" do
      ast = stmt('def hello(one, two = 2, three = 3) end').jump(:params)
      expect(ast.source).to eq 'one, two = 2, three = 3'
    end

    it "handles defs with splats" do
      ast = stmt('def hello(one, *two) end').jump(:params)
      expect(ast.source).to eq 'one, *two'
    end

    if YARD.ruby2?
      it "handles defs with named arguments with default values" do
        ast = stmt('def hello(one, two: 2, three: 3) end').jump(:params)
        expect(ast.source).to eq 'one, two: 2, three: 3'
      end
    end

    if NAMED_OPTIONAL_ARGUMENTS
      it "handles defs with named arguments without default values" do
        ast = stmt('def hello(one, two:, three:) end').jump(:params)
        expect(ast.source).to eq 'one, two:, three:'
      end

      it "handles defs with double splats" do
        ast = stmt('def hello(one, **two) end').jump(:params)
        expect(ast.source).to eq 'one, **two'
      end
    end

    it "ends source properly on array reference" do
      ast = stmt("AS[0, 1 ]   ")
      expect(ast.source).to eq 'AS[0, 1 ]'

      ast = stmt('def x(a = S[1]) end').jump(:params)
      expect(ast.source).to eq 'a = S[1]'

      ast = stmt('a[b[c]]')
      expect(ast.source).to eq 'a[b[c]]'
    end

    it "ends source properly on if/unless mod" do
      %w(if unless while).each do |mod|
        expect(stmt("A=1 #{mod} true").source).to eq "A=1 #{mod} true"
      end
    end

    it "shows proper source for assignment" do
      expect(stmt("A=1").jump(:assign).source).to eq "A=1"
    end

    it "shows proper source for a top_const_ref" do
      s = stmt("::\nFoo::Bar")
      expect(s.jump(:top_const_ref).source).to eq "::\nFoo"
      expect(s).to be_ref
      expect(s.jump(:top_const_ref)).to be_ref
      expect(s.source).to eq "::\nFoo::Bar"
      expect(s.line_range.to_a).to eq [1, 2]
    end

    it "shows proper source for inline heredoc" do
      src = "def foo\n  foo(<<-XML, 1, 2)\n    bar\n\n  XML\nend"
      s = stmt(src)
      t = tokenize(src)
      expect(s.source).to eq src
      expect(t.map {|x| x[1] }.join).to eq src
    end

    it "shows proper source for regular heredoc" do
      src = "def foo\n  x = <<-XML\n  Hello \#{name}!\n  Bye!\n  XML\nend"
      s = stmt(src)
      t = tokenize(src)
      expect(s.source).to eq src
      expect(t.map {|x| x[1] }.join).to eq src
    end

    it "shows proper source for heredoc with comment" do
      src = "def foo\n  x = <<-XML # HI!\n  Hello \#{name}!\n  Bye!\n  XML\nend"
      s = stmt(src)
      t = tokenize(src)
      expect(s.source).to eq src
      expect(t.map {|x| x[1] }.join).to eq src
    end

    it "shows proper source for string" do
      ["'", '"'].each do |q|
        src = "#{q}hello\n\nworld#{q}"
        s = stmt(src)
        expect(s.jump(:string_content).source).to eq "hello\n\nworld"
        expect(s.source).to eq src
      end

      src = '("this is a string")'
      expect(stmt(src).jump(:string_literal).source).to eq '"this is a string"'
    end

    %w(w W i I).each do |tok|
      it "shows proper source for %#{tok}() array" do
        src = "%#{tok}(\na b c\n d e f\n)"
        expect(stmt(src).source).to eq src
      end

      it "shows proper source for %#{tok}{} array" do
        src = "%#{tok}{\na b c\n d e f\n}"
        expect(stmt(src).source).to eq src
      end

      it "shows proper source for %#{tok}[] array" do
        src = "%#{tok}[\na b c\n d e f\n]"
        expect(stmt(src).source).to eq src
      end
    end

    {'i' => :qsymbols_literal, 'I' => :symbols_literal,
     'w' => :qwords_literal, 'W' => :words_literal}.each do |id, sym|
      it "parses %#{id}(...) literals" do
        [
          "TEST = %#{id}(A B C)",
          "TEST = %#{id}(  A  B  C  )",
          "TEST = %#{id}( \nA \nB \nC \n)",
          "TEST = %#{id}(\n\nAD\n\nB\n\nC\n\n)",
          "TEST = %#{id}(\n A\n B\n C\n )"
        ].each do |str|
          node = stmt(str).jump(sym)
          expect(node.source).to eq(str[/(\%#{id}\(.+\))/m, 1])
        end
      end

      it "parses %#{id}{...} literals" do
        [
          "TEST = %#{id}{A B C}",
          "TEST = %#{id}{  A  B  C  }",
          "TEST = %#{id}{ \nA \nB \nC \n}",
          "TEST = %#{id}{\n\nAD\n\nB\n\nC\n\n}",
          "TEST = %#{id}{\n A\n B\n C\n }",
        ].each do |str|
          node = stmt(str).jump(sym)
          expect(node.source).to eq(str[/(\%#{id}\{.+\})/m, 1])
        end
      end

      it "parses %#{id}[...] literals" do
        [
          "TEST = %#{id}[A B C]",
          "TEST = %#{id}[  A  B  C  ]",
          "TEST = %#{id}[ \nA \nB \nC \n]",
          "TEST = %#{id}[\n\nAD\n\nB\n\nC\n\n]",
          "TEST = %#{id}[\n A\n B\n C\n ]",
          "TEST = %#{id}[\n  A]",
        ].each do |str|
          node = stmt(str).jump(sym)
          expect(node.source).to eq(str[/(\%#{id}\[.+\])/m, 1])
        end
      end

      it "tokenizing %#{id}(...) returns correct tokens" do
        toks = tokenize("TEST = %#{id}(A B C)").flatten
        expect(toks.count(:tstring_content)).to eq(3)
      end
    end

    it "properly tokenizes symbols" do
      tokens = tokenize(<<-eof)
        class X
          Foo = :''
          Fuu = :bar
          Bar = :BAR
          Baz = :"B+z"
          Qux = :if
        end
      eof
      symbols = tokens.select {|t| t[0] == :symbol }.map {|t| t[1] }
      expect(symbols).to eq %w(:'' :bar :BAR :"B+z" :if)
    end

    # @bug gh-1313
    it "tokenizes comments in-order" do
      src = <<-eof
        def method
          # Method comment not docstring
        end
      eof

      tokens = tokenize(src.gsub(/^ +/, ''))
      expect(tokens).to eq(tokens.sort_by {|t| t.last })
      expect(tokens.map {|t| t.first }).to eq %i(kw sp ident nl comment kw nl)
    end

    it "orders tokens by line, then by position within the line" do
      tokens = tokenize("module A\n  # x\n  B = 1\nend\n")
      expect(tokens.map {|t| t.first }).to eq(
        %i(kw sp const nl sp comment sp const sp op sp int nl kw nl)
      )

      # heredoc bodies are lexed before the rest of their opening line
      tokens = tokenize("foo(<<-A, 1) # c\n  a\nA\nbar\n")
      expect(tokens.map {|t| t.first }).to eq(
        %i(ident lparen heredoc_beg comma sp int rparen sp comment
           tstring_content heredoc_end ident nl)
      )
      expect(tokens.map {|t| t.last.first }).to eq [1, 1, 1, 1, 1, 1, 1, 1, 1, 2, 3, 4, 4]
    end

    it "parses %w() array in constant declaration" do
      s = stmt(<<-eof)
        class Foo
          FOO = %w( foo bar )
        end
      eof
      expect(s.jump(:qwords_literal).source).to eq '%w( foo bar )'
      if RUBY_VERSION >= '1.9.3' # ripper fix: array node encapsulates qwords
        expect(s.jump(:array).source).to eq '%w( foo bar )'
      end
    end

    it "parses %w() array source in object[] parsed context" do
      s = stmts(<<-eof)
        {}[:key]
        FOO = %w( foo bar )
      eof
      expect(s[1].jump(:array).source).to eq '%w( foo bar )'
    end

    it "parses %w() array source in object[]= parsed context" do
      s = stmts(<<-eof)
        {}[:key] = :value
        FOO = %w( foo bar )
      eof
      expect(s[1].jump(:array).source).to eq '%w( foo bar )'
    end

    it "parses [] as array" do
      s = stmt(<<-eof)
        class Foo
          FOO = ['foo', 'bar']
        end
      eof
      expect(s.jump(:array).source).to eq "['foo', 'bar']"
    end

    it "parses [[]] as array of arrays" do
      s = stmt(<<-eof)
        class Foo
          FOO = [['foo', 'bar']]
        end
      eof
      expect(s.jump(:array).source).to eq "[['foo', 'bar']]"
    end

    it "parses %w() array inside another empty array" do
      s = stmts(<<-eof)
        FOO = [%w( foo bar )]
      eof
      expect(s[0].jump(:array).source).to eq '[%w( foo bar )]'
    end

    it "parses %w() array inside another populated array" do
      s = stmts("FOO = ['1', %w[]]")
      expect(s[0].jump(:array).source).to eq "['1', %w[]]"
    end

    it "shows source for unary minus" do
      expect(stmt("X = - 1").jump(:unary).source).to eq '- 1'
    end

    it "shows source for unary exclamation" do
      expect(stmt("X = !1").jump(:unary).source).to eq '!1'
    end

    it "has the correct line range for class/modules" do
      s = stmt(<<-eof)
        class Foo
          def foo; end



          # Ending comment
        end
      eof
      expect(s.jump(:class).line_range).to eq(1..7)
    end

    it "has the correct line range for blocks" do
      Registry.clear
      ast = YARD.parse_string(<<-eof).enumerator
        module A
          some_method
        end
      eof
      expect(ast.first.block.source.strip).to eq "some_method"
    end

    it "finds lone comments" do
      Registry.clear
      ast = YARD.parse_string(<<-eof).enumerator
        class Foo
          ##
          # comment here


          def foo; end

          # end comment
        end
      eof
      comment = ast.first.last.jump(:comment)
      expect(comment.type).to eq :comment
      expect(comment.docstring_hash_flag).to be true
      expect(comment.docstring.strip).to eq "comment here"

      expect(ast.first.last.last.type).to eq :comment
      expect(ast.first.last.last.docstring).to eq "end comment"
    end

    it "ignores comments whose last line is a lone hyphen" do
      Registry.clear
      ast = YARD.parse_string(<<-eof).enumerator
        # title
        #-
        class Foo; end
      eof

      expect(ast.first.docstring).to be_nil
      expect(ast.map(&:type)).not_to include(:comment)
    end

    it "does not ignore comments when the hyphen is spaced from the hash" do
      Registry.clear
      ast = YARD.parse_string(<<-eof).enumerator
        # title
        # -
        class Foo; end
      eof

      expect(ast.first.docstring).to eq "title\n-"
    end

    it "does not group comments if they don't begin the line" do
      Registry.clear
      YARD.parse_string(<<-eof).enumerator
        class Foo
          CONST1 = 1 # Comment here
          CONST2 = 2 # Another comment here
        end
      eof
      expect(Registry.at("Foo::CONST1").docstring).to eq "Comment here"
      expect(Registry.at("Foo::CONST2").docstring).to eq "Another comment here"
    end

    it "handles comments in the middle of a multi-line statement" do
      Registry.clear
      YARD.parse_string <<-eof
        foo # BREAK
        .bar

        # Documentation
        class Baz; end
      eof
      expect(Registry.at('Baz')).not_to be_nil
      expect(Registry.at('Baz').docstring).to eq 'Documentation'
    end

    %w(if unless).each do |type|
      it "does not get confused by modifier '#{type}' statements" do
        Registry.clear
        YARD.parse_string(<<-eof).enumerator
          module Foo
            #{type} test?
              # Docstring
              class Bar
                # Docstring2
                def foo
                  x #{type} true
                end
              end
            end
          end
        eof

        expect(Registry.at("Foo::Bar").docstring).to eq "Docstring"
        expect(Registry.at("Foo::Bar#foo").docstring).to eq "Docstring2"
      end

      it "supports #{type} statements at start of source" do
        Registry.clear
        YARD.parse_string <<-eof
          #{type} condition?
            class Foo; def bar; #{type} true; end end end
          end
        eof

        expect(log.io.string).to eq ""
        expect(Registry.at('Foo#bar')).not_to eq nil
      end

      it "can handle complex non-modifier '#{type}' statements" do
        Registry.clear
        YARD.parse_string <<-eof
          class Foo
            def initialize(data, options = Hash.new)
              #{type} true; raise "error" end
              @x = ( #{type} 1; true end ) # This line should not blow up
            end
          end
        eof

        expect(log.io.string).to eq ""
        expect(Registry.at('Foo#initialize')).not_to eq nil
      end

      it "does not add comment blocks to #{type}_mod nodes" do
        Registry.clear
        YARD.parse_string(<<-eof).enumerator
          class Foo
            # Docstring
            def bar; end if true
          end
        eof

        expect(Registry.at("Foo#bar").docstring).to eq "Docstring"
      end
    end

    it "removes frozen string line from initial file comments" do
      YARD.parse_string "# frozen_string_literal: true\n# this is a comment\nclass Foo; end"
      YARD.parse_string "# Frozen-string-literal: false\n# this is a comment\nclass Bar; end"

      expect(Registry.at(:Foo).docstring).to eq "this is a comment"
      expect(Registry.at(:Bar).docstring).to eq "this is a comment"
    end

    it "handles compile errors" do
      expect { stmt(":~$ Do not clobber") }.to raise_error(Parser::ParserSyntaxError)
    end

    it "handles cls/mod comments without line spacing" do
      ast = stmt <<-eof
        module A
          # comment 1
          # comment 2
          class B
          end
        end
      eof
      expect(ast.jump(:class).docstring).to eq "comment 1\ncomment 2"
    end

    %w(if unless).each do |type|
      let(:condition_type) { type }
      let(:ast) { stmt '"#{' + type + ' condition?; 42; end}" ' + type + ' verbose?' }
      let(:subject) { ast.jump(:string_embexpr)[0][0].source }

      it "returns correct source for interpolated non-ternary '#{type}' conditionals" do
        is_expected.to eq "#{condition_type} condition?; 42; end"
      end
    end

    it "handles single-line method declaration syntax" do
      YARD.parse_string <<-eof
        class A
          # Adds two numbers
          def add(x) = x + 1
        end
      eof

      expect(Registry.at('A#add').docstring).to eq('Adds two numbers')
    end if RUBY_VERSION >= '3.'

    it "doesn't crash with pattern matching following a case statement" do
      code = <<-RUBY
case value
when 1
  "number"
end

{} => {}
      RUBY

      expect {
        YARD::Parser::Ruby::RubyParser.new(code, nil).parse
      }.not_to raise_error
    end if RUBY_VERSION >= '3.'

    it "doesn't crash with `next` following `:def` symbol after initial `next`" do
      code = <<-RUBY
foo do
  next
  if :def
    next
  end
end
      RUBY

      expect {
        YARD::Parser::Ruby::RubyParser.new(code, nil).parse
      }.not_to raise_error
    end

    it "doesn't crash with mixed pattern matching syntaxes" do
      code = <<-RUBY
case foo
in bar
  return
end
return if foo && foo in []
      RUBY

      expect {
        parser = YARD::Parser::Ruby::RubyParser.new(code, nil)
        parser.parse
      }.not_to raise_error
    end if RUBY_VERSION >= '2.7'

    it "provides correct range for various pattern matching statements" do
      patterns = [
        "{} => {}",
        "{a: 1} => {b: 2}",
        "{x: 'test'} => result",
        "foo in []"
      ]

      patterns.each do |pattern|
        parser = YARD::Parser::Ruby::RubyParser.new(pattern, nil)
        ast = parser.parse.root

        case_node = nil
        ast.traverse do |node|
          if node.type == :case
            case_node = node
            break
          end
        end

        expect(case_node).not_to be_nil, "Pattern #{pattern} should create a case node"
        actual_text = pattern[case_node.source_range]
        expect(actual_text).to eq(pattern),
          "Pattern #{pattern} should have source range covering the full expression, got #{actual_text.inspect}"
      end
    end if RUBY_VERSION >= '3.'

    it "provides correct source range for aref after an array literal" do
      code = <<-RUBY
LIST = [1, 2]
EMPTY = []
NESTED = [[3], *LIST]
VALUE = LIST[0]
      RUBY

      ast = YARD::Parser::Ruby::RubyParser.new(code, nil).parse.root
      aref_node = nil
      ast.traverse do |node|
        if node.type == :aref
          aref_node = node
          break
        end
      end

      expect(aref_node).not_to be_nil
      expect(code[aref_node.source_range]).to eq('LIST[0]')
    end

    it "provides correct source range for aref after array pattern deconstruction" do
      code = <<-RUBY
class Foo
  def check(obj)
    case obj
    in Bar["key", v]
      v
    end
  end

  def fetch(h)
    h["result"]
  end
end
      RUBY

      parser = YARD::Parser::Ruby::RubyParser.new(code, nil)
      ast = parser.parse.root

      aref_node = nil
      ast.traverse do |node|
        if node.type == :aref
          aref_node = node
          break
        end
      end

      expect(aref_node).not_to be_nil
      expect(code[aref_node.source_range]).to eq('h["result"]')
    end if RUBY_VERSION >= '3.'

    it "provides correct source range for aref after find pattern deconstruction" do
      code = <<-RUBY
class Foo
  def check(obj)
    case obj
    in Bar[*, v, *]
      v
    end
  end

  def fetch(h)
    h["result"]
  end
end
      RUBY

      parser = YARD::Parser::Ruby::RubyParser.new(code, nil)
      ast = parser.parse.root

      aref_node = nil
      ast.traverse do |node|
        if node.type == :aref
          aref_node = node
          break
        end
      end

      expect(aref_node).not_to be_nil
      expect(code[aref_node.source_range]).to eq('h["result"]')
    end if RUBY_VERSION >= '3.'

    it "provides correct source range for hash literal after braced hash pattern deconstruction" do
      code = <<-RUBY
class Foo
  def check(obj)
    case obj
    in { name: String }
      "matched"
    end
  end

  def build
    { name: "Alice" }
  end
end
      RUBY

      parser = YARD::Parser::Ruby::RubyParser.new(code, nil)
      ast = parser.parse.root

      hash_node = nil
      ast.traverse do |node|
        if node.type == :hash
          hash_node = node
          break
        end
      end

      expect(hash_node).not_to be_nil
      expect(code[hash_node.source_range]).to eq('{ name: "Alice" }')
    end if RUBY_VERSION >= '3.'

    it "provides correct source range for aref after bare array pattern deconstruction" do
      code = <<-RUBY
class Foo
  def check(obj)
    case obj
    in [a, b]
      a
    end
  end

  def fetch(h)
    h["result"]
  end
end
      RUBY

      parser = YARD::Parser::Ruby::RubyParser.new(code, nil)
      ast = parser.parse.root

      aref_node = nil
      ast.traverse do |node|
        if node.type == :aref
          aref_node = node
          break
        end
      end

      expect(aref_node).not_to be_nil
      expect(code[aref_node.source_range]).to eq('h["result"]')
    end if RUBY_VERSION >= '3.'

    it "provides correct source range for hash literal after bare hash pattern deconstruction" do
      code = <<-RUBY
class Foo
  def check(obj)
    case obj
    in name: String
      "matched"
    end
  end

  def build
    { name: "Alice" }
  end
end
      RUBY

      parser = YARD::Parser::Ruby::RubyParser.new(code, nil)
      ast = parser.parse.root

      hash_node = nil
      ast.traverse do |node|
        if node.type == :hash
          hash_node = node
          break
        end
      end

      expect(hash_node).not_to be_nil
      expect(code[hash_node.source_range]).to eq('{ name: "Alice" }')
    end if RUBY_VERSION >= '3.'

    it "provides correct source range for brace block with bare hash pattern after stabby lambda" do
      code = <<-RUBY
callback = -> { run }
items.select { |item| item in Foo(name:) }
      RUBY

      ast = YARD::Parser::Ruby::RubyParser.new(code, nil).parse.root

      block_node = nil
      ast.traverse do |node|
        if node.type == :brace_block
          block_node = node
          break
        end
      end

      expect(block_node).not_to be_nil
      expect(code[block_node.source_range]).to eq('{ |item| item in Foo(name:) }')
    end if RUBY_VERSION >= '3.'

    it "provides correct range for `next` statement following `def` _symbol_" do
      code = <<-RUBY
foo do
  if :def
    next
  end
end
      RUBY

      parser = YARD::Parser::Ruby::RubyParser.new(code, nil)
      ast = parser.parse.root

      next_node = nil
      ast.traverse do |node|
        if node.type == :next
          next_node = node
          break
        end
      end

      expect(next_node.line_range).to eq(3..3)
      expect(code[next_node.source_range]).to eq('next')
    end

    # @bug gh-1420
    it "parses constant assignment with aref after aref assignment correctly" do
      code = <<-RUBY
module Foo
  a = {}

  # Earlier assignment
  a[:b] = 1

  # This constant fails to parse correctly
  X = a[:b]
end
      RUBY

      parser = YARD::Parser::Ruby::RubyParser.new(code, nil)
      ast = parser.parse.root

      # Find the constant assignment node (X = a[:b])
      assign_node = nil
      ast.traverse do |node|
        if node.type == :assign
          # Check if it's a constant assignment (X = a[:b])
          # Structure: assign[0] = var_field containing const "X"
          #           assign[1] = aref node (a[:b])
          lhs = node[0]
          rhs = node[1]
          if lhs && lhs.type == :var_field && lhs[0] && lhs[0].type == :const &&
             (lhs[0][0] == "X" || lhs[0][0] == :X) && rhs && rhs.type == :aref
            assign_node = node
            break
          end
        end
      end

      expect(assign_node).not_to be_nil, "Should find constant assignment X = a[:b]"

      # Check that the aref node (a[:b]) has a valid source_range
      # The bug causes the ending position to be less than the beginning position
      aref_node = assign_node[1]
      expect(aref_node.type).to eq :aref
      expect(aref_node.source_range).not_to be_nil
      expect(aref_node.source_range.end).to be >= aref_node.source_range.begin,
        "aref node source_range should be valid (ending >= beginning), got #{aref_node.source_range.inspect}. " \
        "This indicates the parser got confused by the previous aref assignment."

      # Verify the source can be extracted correctly
      extracted_source = code[aref_node.source_range]
      expect(extracted_source).to eq "a[:b]"
    end

    it "keeps the parentheses of destructured parameters in a method signature" do
      skip "needs Ruby 2.5 or later" if RUBY_VERSION < "2.5"
      stmt = stmts("def x((a, b), (c, (d, e))) end").first
      expect(stmt.signature).to eq "def x((a, b), (c, (d, e)))"
      expect(stmt.parameters.unnamed_required_params.map(&:source)).to eq ["(a, b)", "(c, (d, e))"]
    end
  end
end if HAVE_RIPPER
