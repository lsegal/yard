# frozen_string_literal: true

RSpec.describe YARD::RegistryResolver do
  include YARD::CodeObjects::NamespaceMapper

  describe '#with_cache' do
    subject { RegistryResolver.new }

    before { Registry.clear }

    it 'remembers misses until the outermost block exits' do
      subject.with_cache do
        subject.with_cache { subject.lookup_by_path('A') }
        CodeObjects::ModuleObject.new(:root, :A)
        expect(subject.lookup_by_path('A')).to be nil
      end
      expect(subject.lookup_by_path('A')).to eq Registry.at('A')
    end

    it 'keeps lookups with different options apart' do
      mod = CodeObjects::ModuleObject.new(:root, :A)
      subject.with_cache do
        expect(subject.lookup_by_path('A', :type => :class)).to be nil
        expect(subject.lookup_by_path('A', :type => :module)).to eq mod
      end
    end

    it 'returns a new proxy for each miss with a proxy fallback' do
      subject.with_cache do
        first = subject.lookup_by_path('A', :proxy_fallback => true)
        expect(subject.lookup_by_path('A', :proxy_fallback => true).object_id).not_to eq first.object_id
      end
    end
  end

  describe '#starts_with_separator_match' do
    subject { RegistryResolver.new }

    it 'should clear cache when a namespace separator is registered' do
      expect(subject.send(:starts_with_separator_match).to_s).not_to include('!')
      register_separator '!', :test_type
      expect(subject.send(:starts_with_separator_match).to_s).to include('!')
    end
  end
end
