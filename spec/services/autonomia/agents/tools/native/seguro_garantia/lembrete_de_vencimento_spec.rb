require 'rails_helper'

# #3991 — o lembrete de vencimento do seguro garantia: uma vez por garantia e por data, na mesma conversa; dentro da janela quem
# escreve é o modelo (o turno é dublado), fora dela o modelo aprovado do WhatsApp oficial; o que não chega ao cliente vai para a equipe.
# A Akad é de mentira (`AkadGarantia`).
RSpec.describe Autonomia::Agents::Tools::Native::SeguroGarantia::LembreteDeVencimento do
  include AkadGarantia

  let(:account) { create(:account, locale: 'pt_BR') }
  let(:contato) { create(:contact, account: account, name: 'Ana Souza') }
  # Um canal sem janela e sem envio de fora (`Channel::Api`): a fala do modelo sai na hora.
  let(:caixa_api) { create(:inbox, account: account, channel: create(:channel_api, account: account)) }
  let(:conversa) { create(:conversation, account: account, inbox: caixa_api, contact: contato, assignee: nil) }
  let(:agente) { Autonomia::Agents::Agent.create!(account: account, name: 'Garantia', agent_type: 'custom') }
  let(:hoje) { Date.new(2027, 5, 31) }
  let(:emissoes) { Autonomia::Agents::EmissaoDeGarantia }
  let(:turno) { Autonomia::Agents::Operate::ResponderAoEventoDaGarantia }
  let(:resultado) { Autonomia::Agents::Operate::Responder::Result }

  around { |exemplo| no_ambiente_da_akad { exemplo.run } }

  before do
    enable_test_encryption!
    travel_to Time.utc(2027, 5, 31, 13, 0, 0)
    acesso_akad(agente)
    allow(Autonomia::Agents::Config).to receive(:enabled?).and_return(true)
    allow_any_instance_of(Autonomia::Agents::Agent).to receive(:atende_cliente?).and_return(true) # rubocop:disable RSpec/AnyInstance
    stub_apolice('Em Vigência')
  end

  def por_na_caixa(na_conversa)
    Autonomia::Agents::AgentInbox.create!(agent: agente, inbox: na_conversa.inbox, account: account, agent_bot: create(:agent_bot, account: account))
  end

  def emissao(na_conversa: conversa, vence_em: hoje + 20, **troca)
    por_na_caixa(na_conversa) unless Autonomia::Agents::AgentInbox.exists?(inbox_id: na_conversa.inbox_id)
    cotacao = cotacao_de_garantia(na_conversa, agente, garantia: { 'modalidade' => 'executante', 'numero_do_documento' => '45/2026' })
    cotacao.update_columns(created_at: 40.days.ago) # rubocop:disable Rails/SkipsModelValidations
    emissoes.create!({ account: account, conversation: na_conversa, cotacao: cotacao, chave_da_garantia: 'g-1', estado: 'emitida', tentativa: 't',
                       tentada_em: 30.days.ago, parcelas: 2, certificado: AkadGarantia::CERTIFICADO, vence_em: vence_em,
                       proposta: cotacao.cotacao.slice('numero', 'identificador', 'operacao') }.merge(troca))
  end

  def stub_apolice(situacao)
    stub_akad
    corpo = [{ 'certificateNumber' => AkadGarantia::CERTIFICADO, 'policyNumber' => '1', 'status' => situacao, 'url' => nil }]
    stub_request(:get, "#{AkadGarantia::API}/reports/api/policies/getall").with(query: hash_including({}))
                                                                          .to_return(status: 200, body: corpo.to_json)
  end

  def lembrar(registro, dia: hoje)
    described_class.new(registro.reload, hoje: dia).lembrar
    registro.reload
  end

  # O turno do modelo, dublado: a fala que ele postaria, com a marca do evento.
  def modelo_fala(registro)
    allow(turno).to receive(:new).and_wrap_original do |original, **argumentos|
      instancia = original.call(**argumentos)
      allow(instancia).to receive(:perform) do
        marca = argumentos[:evento].marca
        fala = create(:message, account: account, inbox: registro.conversation.inbox, conversation: registro.conversation,
                                message_type: :outgoing, content: 'Oi, Ana! A sua garantia vence em 20/06.',
                                content_attributes: { Autonomia::Agents::Tools::EventoDaGarantia::CHAVE => marca })
        resultado.new(status: :replied, message: fala)
      end
      instancia
    end
  end

  def modelo_falha
    allow(turno).to receive(:new).and_wrap_original do |original, **argumentos|
      instancia = original.call(**argumentos)
      allow(instancia).to receive(:perform).and_return(resultado.new(status: :silenced, error: 'ia_falhou'))
      instancia
    end
  end

  def notas(na_conversa = conversa)
    na_conversa.messages.where(private: true).pluck(:content)
  end

  def publicas(na_conversa = conversa)
    na_conversa.messages.where(private: false, message_type: :outgoing)
  end

  describe 'quando' do
    it 'só a partir de 30 dias antes, e nunca no dia do vencimento ou depois', :aggregate_failures do
      expect(lembrar(emissao(vence_em: hoje + 31)).lembrete).to eq({})
      expect(lembrar(emissao(chave_da_garantia: 'g-2', vence_em: hoje)).lembrete).to eq({})
      expect(publicas).to be_empty
    end

    it 'só a garantia emitida' do
      expect(lembrar(emissao(estado: 'incerta')).lembrete).to eq({})
    end
  end

  describe 'dentro da janela' do
    it 'o modelo escreve o lembrete no turno de evento, com os fatos da garantia, e a passada confere no canal', :aggregate_failures do
      registro = emissao
      modelo_fala(registro)

      expect { lembrar(registro) }.to have_enqueued_job(Autonomia::Agents::Contratados::LembrarVencimentoJob).with(registro.id)

      expect(turno).to have_received(:new) do |**argumentos|
        expect(argumentos[:evento].nota_do_sistema).to include('o seguro garantia do contrato 45/2026 vale até 20/06/2027')
      end
      expect(registro.lembrete).to include('para' => '2027-06-20', 'estado' => 'enviado', 'mensagem' => publicas.last.id)
    end

    it 'uma vez só: o lembrete feito não sai de novo, e a garantia com outra data ganha outro', :aggregate_failures do
      registro = emissao
      modelo_fala(registro)
      lembrar(registro)
      registro.update!(lembrete: registro.lembrete.merge('estado' => 'entregue'))

      expect { lembrar(registro) }.not_to change(publicas, :count)

      registro.update!(vence_em: hoje + 25)
      expect { lembrar(registro) }.to change(publicas, :count).by(1)
      expect(registro.lembrete).to include('para' => '2027-06-25', 'estado' => 'enviado')
    end

    it 'a IA que falha tenta de novo uma vez; na segunda, a equipe recebe a nota com a sugestão de mensagem', :aggregate_failures do
      registro = emissao
      modelo_falha

      expect { lembrar(registro) }.to have_enqueued_job(Autonomia::Agents::Contratados::LembrarVencimentoJob).with(registro.id)
      expect(registro.lembrete).to eq('para' => '2027-06-20', 'falhas_da_ia' => 1)

      lembrar(registro)

      expect(registro.lembrete).to include('estado' => 'equipe', 'motivo' => 'ia_falhou')
      expect(notas.last).to include('do contrato 45/2026', '20/06/2027', 'Olá, Ana! O seguro garantia do contrato 45/2026 vale até 20/06/2027')
      expect(publicas).to be_empty
    end

    describe 'a passada que morreu no meio do envio' do
      def no_meio(registro, desde:)
        registro.update!(lembrete: { 'para' => registro.vence_em.iso8601, 'estado' => 'mandando', 'em' => desde.ago.iso8601 })
      end

      it 'recente: espera, porque ela ainda pode estar falando' do
        registro = emissao
        modelo_fala(registro)
        no_meio(registro, desde: 1.minute)

        expect { lembrar(registro) }.not_to change(publicas, :count)
      end

      it 'sem mensagem na conversa, tenta de novo' do
        registro = emissao
        modelo_fala(registro)
        no_meio(registro, desde: 11.minutes)

        expect { lembrar(registro) }.to change(publicas, :count).by(1)
        expect(registro.lembrete).to include('estado' => 'enviado')
      end

      it 'sem mensagem e passada a data do lembrete, a equipe sabe que ele não saiu', :aggregate_failures do
        registro = emissao(vence_em: hoje)
        no_meio(registro, desde: 11.minutes)

        expect(lembrar(registro).lembrete).to include('estado' => 'equipe', 'motivo' => 'interrompido')
        expect(publicas).to be_empty
      end

      it 'com a mensagem dela na conversa, fica como enviado, sem falar de novo', :aggregate_failures do
        registro = emissao
        modelo_fala(registro)
        lembrar(registro)
        fala = publicas.last
        no_meio(registro, desde: 11.minutes)

        expect { lembrar(registro) }.not_to change(publicas, :count)
        expect(registro.lembrete).to include('estado' => 'enviado', 'mensagem' => fala.id)
      end
    end

    it 'o cliente no meio de um turno faz esperar, sem falar' do
      registro = emissao
      allow(Autonomia::Agents::Operate::TurnoEmCurso).to receive(:em_curso?).and_return(true)

      expect { lembrar(registro) }.to have_enqueued_job(Autonomia::Agents::Contratados::LembrarVencimentoJob).with(registro.id)
      expect(registro.lembrete).to eq({})
    end
  end

  describe 'fora da janela, no WhatsApp oficial' do
    let(:caixa) { caixa_oficial(account) }
    let(:oficial) { create(:conversation, account: account, inbox: caixa, contact: contato, assignee: nil) }

    it 'manda o modelo aprovado de utilidade, com o nome, a garantia e a data', :aggregate_failures do
      aprovar_modelos(caixa, 'garantia_vencimento')
      registro = emissao(na_conversa: oficial)

      lembrar(registro)

      mensagem = publicas(oficial).last
      expect(mensagem.content).to eq('Olá, Ana! O seguro garantia do contrato 45/2026 vale até 20/06/2027. O contrato foi prorrogado ' \
                                     'ou mudou alguma coisa, como valor, prazo ou aditivo? Responda por aqui que a gente cuida da ' \
                                     'atualização. Se não mudou nada, é só avisar.')
      expect(mensagem.additional_attributes['template_params']).to include(
        'name' => 'garantia_vencimento_v1', 'processed_params' => { 'body' => { '1' => 'Ana', '2' => 'do contrato 45/2026', '3' => '20/06/2027' } }
      )
      expect(registro.lembrete).to include('estado' => 'enviado', 'mensagem' => mensagem.id)
    end

    it 'o modelo em análise espera a próxima varredura; na terceira, a equipe', :aggregate_failures do
      aprovar_modelos(caixa, 'garantia_vencimento')
      caixa.channel.update_columns(message_templates: caixa.channel.message_templates.map { |modelo| modelo.merge('status' => 'PENDING') }) # rubocop:disable Rails/SkipsModelValidations
      registro = emissao(na_conversa: oficial)

      2.times { lembrar(registro) }
      expect(registro.lembrete).to eq('para' => '2027-06-20', 'tentativas' => 2)

      lembrar(registro)
      expect(registro.lembrete).to include('estado' => 'equipe', 'motivo' => 'em_analise')
      expect(notas(oficial).last).to include('está em análise no WhatsApp')
    end

    it 'o modelo em análise na véspera do vencimento vai para a equipe, sem esperar a varredura que não vem' do
      aprovar_modelos(caixa, 'garantia_vencimento')
      caixa.channel.update_columns(message_templates: caixa.channel.message_templates.map { |modelo| modelo.merge('status' => 'PENDING') }) # rubocop:disable Rails/SkipsModelValidations
      registro = emissao(na_conversa: oficial, vence_em: hoje + 1)

      expect(lembrar(registro).lembrete).to include('estado' => 'equipe', 'motivo' => 'em_analise')
    end

    it 'sem a autorização do dono para criar o modelo, a equipe recebe a nota com o motivo', :aggregate_failures do
      registro = emissao(na_conversa: oficial)

      lembrar(registro)

      expect(registro.lembrete).to include('estado' => 'equipe', 'motivo' => 'sem_consentimento')
      expect(notas(oficial).last).to include('não autorizou o sistema a criar modelos')
      expect(publicas(oficial)).to be_empty
    end

    it 'a outra passada que mandou no meio desta ganha: esta não manda de novo', :aggregate_failures do
      aprovar_modelos(caixa, 'garantia_vencimento')
      registro = emissao(na_conversa: oficial)
      allow(Whatsapp::Templates::Garantir).to receive(:call).and_wrap_original do |original, **argumentos|
        # Pela tabela, não pelo objeto: o serviço guarda o lembrete que leu antes, e é contra ele que compara.
        de_outra = { 'para' => '2027-06-20', 'estado' => 'enviado', 'em' => Time.current.iso8601, 'mensagem' => 0 }
        emissoes.where(id: registro.id).update_all(lembrete: de_outra) # rubocop:disable Rails/SkipsModelValidations
        original.call(**argumentos)
      end

      lembrar(registro)

      expect(publicas(oficial)).to be_empty
      expect(registro.lembrete).to include('estado' => 'enviado', 'mensagem' => 0)
    end

    it 'a passada que morreu depois de mandar o modelo: ele vale, e não sai outro', :aggregate_failures do
      aprovar_modelos(caixa, 'garantia_vencimento')
      registro = emissao(na_conversa: oficial)
      lembrar(registro)
      modelo = publicas(oficial).last
      registro.update!(lembrete: { 'para' => registro.vence_em.iso8601, 'estado' => 'mandando', 'em' => 11.minutes.ago.iso8601 })

      expect { lembrar(registro) }.not_to change(publicas(oficial), :count)
      expect(registro.lembrete).to include('estado' => 'enviado', 'mensagem' => modelo.id)
    end

    it 'a caixa desconectada vai para a equipe, sem tentar' do
      allow_any_instance_of(Channel::Whatsapp).to receive(:reauthorization_required?).and_return(true) # rubocop:disable RSpec/AnyInstance
      registro = emissao(na_conversa: oficial)

      lembrar(registro)

      expect(registro.lembrete).to include('estado' => 'equipe', 'motivo' => 'caixa_desconectada')
      expect(notas(oficial).last).to include('está desconectada')
    end
  end

  it 'fora da janela num canal que não manda modelo, a equipe' do
    allow_any_instance_of(Conversation).to receive(:can_reply_automatically?).and_return(false) # rubocop:disable RSpec/AnyInstance
    registro = emissao

    lembrar(registro)

    expect(registro.lembrete).to include('estado' => 'equipe', 'motivo' => 'janela_fechada')
  end

  it 'a conversa do chat do site vai para a equipe: o cliente só veria a mensagem se voltasse ao site', :aggregate_failures do
    do_site = create(:conversation, account: account, contact: contato, assignee: nil)
    registro = emissao(na_conversa: do_site)

    lembrar(registro)

    expect(registro.lembrete).to include('estado' => 'equipe', 'motivo' => 'chat_do_site')
    expect(notas(do_site).last).to include('chat do site')
    expect(publicas(do_site)).to be_empty
  end

  it 'a conversa com uma pessoa da equipe vai para ela, e o agente não escreve' do
    registro = emissao
    conversa.update!(assignee: create(:user, account: account))

    lembrar(registro)

    expect(registro.lembrete).to include('estado' => 'equipe', 'motivo' => 'com_pessoa')
    expect(publicas).to be_empty
  end

  describe 'quando não cabe avisar, ninguém recebe nada' do
    it 'a conversa apagada' do
      registro = emissao
      registro.update!(conversation: nil)

      expect(lembrar(registro).lembrete).to include('estado' => 'dispensado', 'motivo' => 'sem_conversa')
    end

    it 'o cliente que já voltou e cotou de novo a mesma garantia' do
      registro = emissao
      cotacao_de_garantia(conversa, agente, chave_da_garantia: 'g-1')

      expect(lembrar(registro).lembrete).to include('estado' => 'dispensado', 'motivo' => 'cotada_de_novo')
      expect(notas).to be_empty
    end

    # #4061: num processo, outra ação tem a mesma chave.
    it 'num processo, só a mesma garantia cotada de novo dispensa; a de outra ação, não' do
      registro = emissao
      registro.cotacao.update!(cotacao: registro.cotacao.cotacao.merge('garantia' => { 'modalidade' => 'civel', 'acao' => 'cobranca' }))
      motivo = -> { Autonomia::Agents::Tools::Native::SeguroGarantia::DispensaDoLembrete.motivo(registro.reload) }
      processo = { modalidade: 'civel', numero_do_documento: '' }

      cotacao_de_garantia(conversa, agente, chave_da_garantia: 'g-1', garantia: { **processo, acao: 'execucao' })
      expect(motivo.call).to be_nil

      cotacao_de_garantia(conversa, agente, chave_da_garantia: 'g-1', garantia: { **processo, acao: 'cobranca' })
      expect(motivo.call).to eq('cotada_de_novo')

      # Sem a cotação de origem não há como saber: o lembrete sai.
      registro.update!(cotacao: nil, proposta: registro.proposta.merge('operacao' => 'PROTECTOR_CIVEL'))
      expect(motivo.call).to be_nil
    end

    it 'a apólice cancelada na Akad' do
      stub_apolice('Cancelada')

      expect(lembrar(emissao).lembrete).to include('estado' => 'dispensado', 'motivo' => 'cancelada')
    end

    it 'o cliente que pediu para não receber mensagens' do
      contato.update!(blocked: true)

      expect(lembrar(emissao).lembrete).to include('estado' => 'dispensado', 'motivo' => 'contato_recusou')
    end
  end

  describe 'depois de mandar' do
    def enviado(registro, **mensagem)
      fala = create(:message, account: account, inbox: conversa.inbox, conversation: conversa, message_type: :outgoing, content: 'Oi', **mensagem)
      registro.update!(lembrete: { 'para' => registro.vence_em.iso8601, 'estado' => 'enviado', 'em' => 1.hour.ago.iso8601, 'mensagem' => fala.id })
      fala
    end

    it 'o canal confirmou a entrega: entregue' do
      registro = emissao
      enviado(registro, status: :delivered)

      expect(lembrar(registro).lembrete).to include('estado' => 'entregue')
    end

    describe 'no WhatsApp oficial, com o id da Meta e sem a confirmação da entrega' do
      let(:oficial) { create(:conversation, account: account, inbox: caixa_oficial(account), contact: contato, assignee: nil) }

      def mandado(registro, **mensagem)
        fala = create(:message, account: account, inbox: oficial.inbox, conversation: oficial, message_type: :outgoing, content: 'Oi',
                                source_id: 'wamid.1', **mensagem)
        registro.update!(lembrete: { 'para' => registro.vence_em.iso8601, 'estado' => 'enviado', 'em' => Time.current.iso8601,
                                     'mensagem' => fala.id })
        fala
      end

      it 'espera: a Meta ainda pode recusar o modelo' do
        registro = emissao(na_conversa: oficial)
        mandado(registro)

        expect(lembrar(registro).lembrete).to include('estado' => 'enviado')
      end

      it 'a recusa que chega depois vai para a equipe' do
        registro = emissao(na_conversa: oficial)
        mandado(registro).update!(status: :failed)
        travel 2.hours

        expect(lembrar(registro).lembrete).to include('estado' => 'equipe', 'motivo' => 'nao_saiu')
      end

      it 'passada a espera sem falha, entregue' do
        registro = emissao(na_conversa: oficial)
        mandado(registro)
        travel 21.hours

        expect(lembrar(registro).lembrete).to include('estado' => 'entregue')
      end
    end

    it 'o canal recusou: a equipe manda', :aggregate_failures do
      registro = emissao
      enviado(registro, status: :failed)

      expect(lembrar(registro).lembrete).to include('estado' => 'equipe', 'motivo' => 'nao_saiu')
      expect(notas.last).to include('o canal não entregou a mensagem')
    end
  end
end
