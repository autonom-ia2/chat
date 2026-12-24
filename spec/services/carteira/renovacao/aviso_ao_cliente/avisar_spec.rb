require 'rails_helper'

# #4143: o lembrete da renovação sai uma vez, pelo WhatsApp da conta, com o texto certo. A Meta e o conector são falsos.
RSpec.describe Carteira::Renovacao::AvisoAoCliente::Avisar do
  let(:hoje) { Date.new(2026, 11, 12) }
  let(:account) { conta_com_carteira(name: 'Corretora Exemplo', reporting_timezone: 'America/Sao_Paulo') }
  let(:marina) { create(:contact, account: account, name: 'Marina Exemplo', phone_number: '+5511900000023') }
  let(:do_celular) { caixa_do_celular(account) }
  let(:oficial) { caixa_oficial(account) }
  let!(:seguro) { criar_apolice(marina, tipo: 'auto', seguradora: 'Porto', fim_vigencia: hoje + 30, created_at: 90.days.ago) }
  let(:texto_dos_30) do
    'Olá, Marina! Aqui é da equipe Corretora Exemplo. O seu seguro auto da Porto vale até 12/12/2026. Quer renovar? ' \
      'Responda por aqui que a gente cuida.'
  end

  before { travel_to(Time.utc(2026, 11, 12, 15)) }

  def avisar(config)
    described_class.new(config, marina.id).call
  end

  def lembretes
    Message.outgoing.where(account_id: account.id)
  end

  describe 'pelo WhatsApp conectado no celular' do
    let(:config) { ligar_lembrete(account, caixa: do_celular) }

    it 'manda o texto na conversa aberta do cliente, sem remetente, e a história do seguro guarda' do
      conversa = conversa_com(marina, do_celular, quando: 40.days.ago)

      mensagem = avisar(config)

      expect(mensagem).to have_attributes(conversation: conversa, content: texto_dos_30, sender: nil, private: false)
      expect(lembretes_de(seguro).sole).to have_attributes(
        tipo: 'aviso_renovacao_enviado', user: nil,
        valores: { 'marco' => 30, 'vigencia' => '2026-12-12', 'mensagem_id' => mensagem.id }
      )
    end

    it 'rodar de novo não manda outra' do
      conversa_com(marina, do_celular, quando: 40.days.ago)

      expect { 2.times { avisar(config) } }.to change(lembretes, :count).by(1)
    end

    # As duas já conferiram tudo; a de fora só chega à trava depois de a outra mandar.
    it 'duas passadas ao mesmo tempo mandam uma só' do
      conversa_com(marina, do_celular, quando: 40.days.ago)
      envio = Carteira::Renovacao::AvisoAoCliente::Envio
      chamou = false
      allow(envio).to receive(:new).and_wrap_original do |original, *args|
        original.call(*args).tap do |este|
          allow(este).to receive(:impedimento).and_wrap_original do |conferir|
            conferir.call.tap do
              primeira = !chamou
              chamou = true
              avisar(config) if primeira
            end
          end
        end
      end

      expect { avisar(config) }.to change(lembretes, :count).by(1)
    end

    it 'espera quando a equipe e o cliente estão conversando' do
      conversa_com(marina, do_celular, quando: 30.minutes.ago)

      expect(avisar(config)).to be_nil
      expect(lembretes_de(seguro)).to be_empty
    end

    it 'espera com o WhatsApp desconectado' do
      conversa_com(marina, do_celular, quando: 40.days.ago)
      Waha::Conexao.aberta_da(do_celular).update!(conectada_em: 3.days.ago, caiu_em: 1.day.ago, confirmada_em: 1.day.ago)

      expect(avisar(config)).to be_nil
      expect(lembretes_de(seguro)).to be_empty
    end

    it 'fala do pacote quando mais de um seguro acaba no mesmo dia, e cada um guarda na sua história' do
      conversa_com(marina, do_celular, quando: 40.days.ago)
      de_vida = criar_apolice(marina, tipo: 'vida', fim_vigencia: hoje + 30, created_at: 90.days.ago)

      mensagem = avisar(config)

      expect(mensagem.content).to include('O seu pacote de 2 seguros vale até 12/12/2026.')
      expect([seguro, de_vida].map { |apolice| lembretes_de(apolice).sole.valores['mensagem_id'] }).to eq([mensagem.id] * 2)
    end

    it 'sem o nome do cliente, o texto continua inteiro' do
      marina.update!(name: '+55 11 90000-0023')
      conversa_com(marina, do_celular, quando: 40.days.ago)

      expect(avisar(config).content).to start_with('Olá, cliente! Aqui é da equipe')
    end

    describe 'na primeira conversa com o cliente' do
      around { |example| with_modified_env('WAHA_API_URL' => 'https://waha.test', 'WAHA_API_KEY' => 'chave-exemplo') { example.run } }

      def conector_responde(corpo, status: 200, numero: '5511900000023')
        stub_request(:get, 'https://waha.test/api/contacts/check-exists')
          .with(query: { phone: numero, session: '5511900001111' })
          .to_return(status: status, body: corpo.to_json, headers: { 'Content-Type' => 'application/json' })
      end

      it 'abre a conversa quando o número tem WhatsApp' do
        conector_responde({ numberExists: true, chatId: '5511900000023@c.us' })

        expect(avisar(config).conversation).to have_attributes(contact_id: marina.id, inbox_id: do_celular.id, status: 'open')
      end

      it 'o número que não tem WhatsApp fica na história, e não se insiste' do
        conector_responde({ numberExists: false })

        expect([avisar(config), avisar(config)]).to eq([nil, nil])
        expect(lembretes_de(seguro).sole.tipo).to eq('aviso_nao_saiu')
        expect(Conversation.where(contact_id: marina.id)).to be_empty
      end

      it 'a conta que desliga durante a conferência não manda nada' do
        stub_request(:get, 'https://waha.test/api/contacts/check-exists').with(query: hash_including({})).to_return do
          Carteira::RenovacaoConfig.find(config.id).update!(aviso_ligado_em: nil)
          { status: 200, body: { numberExists: true, chatId: '5511900000023@c.us' }.to_json, headers: { 'Content-Type' => 'application/json' } }
        end

        expect(avisar(config)).to be_nil
        expect([lembretes.count, lembretes_de(seguro).count]).to eq([0, 0])
      end

      it 'o seguro corrigido durante a conferência sai na próxima passada, com a data nova' do
        stub_request(:get, 'https://waha.test/api/contacts/check-exists').with(query: hash_including({})).to_return do
          Carteira::Apolice.find(seguro.id).update!(fim_vigencia: hoje + 28)
          { status: 200, body: { numberExists: true, chatId: '5511900000023@c.us' }.to_json, headers: { 'Content-Type' => 'application/json' } }
        end

        expect(avisar(config)).to be_nil
        expect(avisar(config).content).to include('vale até 10/12/2026')
        expect(lembretes_de(seguro).sole.valores).to include('marco' => 30, 'vigencia' => '2026-12-10')
      end

      it 'o número que o conector recusa descansa; corrigido o telefone, o novo é tentado logo' do
        recusado = conector_responde({}, status: 422)
        2.times { avisar(config) }
        expect(recusado).to have_been_requested.once
        expect(lembretes_de(seguro)).to be_empty

        marina.update!(phone_number: '+5511900000024')
        conector_responde({ numberExists: true, chatId: '5511900000024@c.us' }, numero: '5511900000024')
        expect(avisar(config)).to be_present
      ensure
        Redis::Alfred.delete("carteira:lembrete_recusado:#{do_celular.id}:#{marina.id}")
      end

      it 'com o conector fora do ar, tenta de novo depois' do
        conector_responde({}, status: 500)

        expect(avisar(config)).to be_nil
        expect(lembretes_de(seguro)).to be_empty
      end
    end
  end

  describe 'pelo WhatsApp oficial' do
    let(:config) { ligar_lembrete(account, caixa: oficial) }

    before { autorizar_custo(account) }

    it 'fora da conversa aberta, manda o modelo aprovado com os botões' do
      modelos_do_lembrete(oficial, { 30 => 'APPROVED' })

      mensagem = avisar(config)

      expect(mensagem.content).to eq(texto_dos_30)
      expect(mensagem.additional_attributes['template_params']).to include(
        'name' => 'renovacao_aviso_30_dias_v1', 'language' => 'pt_BR',
        'processed_params' => {
          'body' => { '1' => 'Marina', '2' => 'Corretora Exemplo', '3' => 'seguro auto da Porto', '4' => '12/12/2026' },
          'buttons' => [{ 'type' => 'quick_reply', 'payload' => 'renovacao_quero' }, { 'type' => 'quick_reply', 'payload' => 'renovacao_nao_quero' }]
        }
      )
    end

    it 'com a conversa aberta, manda o texto, sem gastar modelo' do
      conversa_com(marina, oficial, quando: 5.hours.ago)

      mensagem = avisar(config)

      expect(mensagem.content).to eq(texto_dos_30)
      expect(mensagem.additional_attributes['template_params']).to be_nil
    end

    it 'com o telefone da ficha trocado, vai para o novo, nunca para o antigo' do
      modelos_do_lembrete(oficial, { 30 => 'APPROVED' })
      antiga = conversa_com(marina, oficial, quando: 5.hours.ago, numero: '+5511900000099')

      conversa = avisar(config).conversation

      expect(conversa).not_to eq(antiga)
      expect(conversa.contact_inbox).to have_attributes(contact_id: marina.id, source_id: '5511900000023')
    end

    it 'o número guardado sem o nono dígito é o mesmo cliente' do
      marina.update!(phone_number: '+5511987650023')
      conversa = conversa_com(marina, oficial, quando: 5.hours.ago, numero: '+551187650023')

      expect(avisar(config).conversation).to eq(conversa)
    end

    it 'com o modelo do dia em análise, sai o texto de outro já aprovado' do
      modelos_do_lembrete(oficial, { 30 => 'PENDING', 15 => 'APPROVED' })

      mensagem = avisar(config)

      expect(mensagem.additional_attributes['template_params']['name']).to eq('renovacao_aviso_15_dias_v1')
      expect(mensagem.content).to include('Quer que a gente cuide da renovação?')
      expect(lembretes_de(seguro).sole.valores['marco']).to eq(30)
    end

    it 'com todos em análise, espera e não perde: aprovado dias depois, sai' do
      modelos_do_lembrete(oficial, { 30 => 'PENDING', 15 => 'PENDING', 7 => 'PENDING' })
      antes = avisar(config)
      travel 4.days
      modelos_do_lembrete(oficial, { 30 => 'APPROVED', 15 => 'PENDING', 7 => 'PENDING' })

      expect([antes, avisar(config)&.content]).to eq([nil, texto_dos_30])
    end

    it 'sem a autorização do custo, nada sai fora da conversa aberta' do
      modelos_do_lembrete(oficial, { 30 => 'APPROVED' })
      WhatsappTemplateConsent.create!(account: account, marca: 'utility', acao: WhatsappTemplateConsent::DESLIGOU, versao_aviso: 'v1',
                                      texto_aviso: 'Aviso.')

      expect(avisar(config)).to be_nil
    end

    it 'o modelo que a Meta classificou como propaganda só sai com a autorização de propaganda' do
      modelos_do_lembrete(oficial, { 30 => 'APPROVED' }, categoria: 'MARKETING')
      sem_autorizar = avisar(config)
      autorizar_custo(account, marca: 'marketing')

      expect([sem_autorizar, avisar(config)&.content]).to eq([nil, texto_dos_30])
    end
  end
end
