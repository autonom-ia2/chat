require 'rails_helper'

# #3451: a troca automática da Webshare substitui o IP que fica sem responder, e a fatia da env não acompanhava.
RSpec.describe WhatsappProxy::Pool do
  let(:account) { create(:account) }

  around do |example|
    with_modified_env(WEBSHARE_DATACENTER_PROXY_ADDRESSES: '10.0.0.1,10.0.0.2,10.0.0.3') { example.run }
  end

  before { Redis::Alfred.delete('whatsapp_proxy:alert:ip_da_fatia_sumiu:datacenter') }

  describe 'slice' do
    it 'follows each IP of the env to its current replacement, also in a chain' do
      pool = fake_pool('datacenter', [], replacements: { '10.0.0.1' => ['10.9.0.1'], '10.9.0.1' => ['10.9.0.2'], '10.7.0.1' => ['10.7.0.2'] })

      expect(pool.slice).to eq(%w[10.9.0.2 10.0.0.2 10.0.0.3])
      expect(pool.env_slice).to eq(%w[10.0.0.1 10.0.0.2 10.0.0.3])
    end

    it 'stops on a loop of replacements and never repeats an IP' do
      pool = fake_pool('datacenter', [], replacements: { '10.0.0.1' => ['10.0.0.2'], '10.0.0.2' => ['10.0.0.1'] })

      expect(pool.slice).to eq(%w[10.0.0.1 10.0.0.2 10.0.0.3])
    end

    it 'keeps an IP that is in the plan again, and every listed replacement of an IP that left twice' do
      listed = [webshare_proxy(id: 2, address: '10.0.0.2'), webshare_proxy(id: 91, address: '10.9.0.1'),
                webshare_proxy(id: 92, address: '10.9.0.2')]
      pool = fake_pool('datacenter', listed, replacements: { '10.0.0.1' => %w[10.9.0.1 10.9.0.2], '10.0.0.2' => ['10.9.0.3'] })

      expect(pool.slice).to eq(%w[10.9.0.1 10.9.0.2 10.0.0.2 10.0.0.3])
    end

    it 'never takes a replacement that is a lookup or reserved IP of this stack' do
      with_modified_env(WEBSHARE_LOOKUP_PROXY_ADDRESSES: '10.9.0.1', WEBSHARE_RESERVED_PROXY_ADDRESSES: '10.9.0.2') do
        pool = fake_pool('datacenter', [], replacements: { '10.0.0.1' => ['10.9.0.1'], '10.0.0.2' => ['10.9.0.2'] })

        expect(pool.slice).to eq(%w[10.0.0.1 10.0.0.2 10.0.0.3])
      end
    end

    it 'offers the replacement and does not warn about the IP that left' do
      replacement = webshare_proxy(id: 91, address: '10.9.0.1')
      listed = [replacement, webshare_proxy(id: 2, address: '10.0.0.2'), webshare_proxy(id: 3, address: '10.0.0.3')]
      pool = fake_pool('datacenter', listed, replacements: { '10.0.0.1' => ['10.9.0.1'] })

      log = capture_log { expect(pool.candidates.map(&:address)).to include('10.9.0.1') }

      expect(log).not_to include('ip_da_fatia_sumiu')
      expect(log).to include('1 substituto(s) de IP trocado pela Webshare')
    end

    it 'fails like the proxy list when the list of replacements fails (never half a slice)' do
      client = instance_double(Webshare::Client, configured?: true, proxies: [])
      allow(client).to receive(:replacements).and_raise(Webshare::Client::Error, 'webshare_replaced_incomplete')

      expect { described_class.new('datacenter', client: client).slice }
        .to raise_error(Webshare::Client::Error, 'webshare_replaced_incomplete')
    end
  end

  describe 'IP of the slice gone without a replacement' do
    let(:listed) { [webshare_proxy(id: 2, address: '10.0.0.2'), webshare_proxy(id: 3, address: '10.0.0.3')] }

    before { allow(WhatsappProxy::Alert).to receive(:notify!).and_call_original }

    def expect_alert(level, **counts)
      expect(WhatsappProxy::Alert).to have_received(:notify!)
        .with('ip_da_fatia_sumiu', a_string_including('1 IP(s) da fatia', 'sem substituto'),
              hash_including(level: level, pool: 'datacenter', count: 1, **counts))
    end

    it 'measures the damage and is urgent with a number stuck on it' do
      waha_session!('5511900000001', account)
      assign_proxy!('5511900000001', webshare_proxy(id: 1, address: '10.0.0.1'), account: account)

      fake_pool('datacenter', listed).slice

      expect_alert(:error, serving: 2, free: 2, stranded: 1)
    end

    it 'is only a warning when nobody is stuck and there are free IPs left' do
      fake_pool('datacenter', listed).slice

      expect_alert(:warning, serving: 2, free: 2, stranded: 0)
    end

    it 'is urgent when at most one free IP is left, even with nobody stuck' do
      waha_session!('5511900000002', account)
      assign_proxy!('5511900000002', webshare_proxy(id: 2, address: '10.0.0.2'), account: account)

      fake_pool('datacenter', listed).slice

      expect_alert(:error, serving: 2, free: 1, stranded: 0)
    end
  end
end
