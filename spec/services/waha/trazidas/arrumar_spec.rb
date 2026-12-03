require 'rails_helper'

# #3326 — como cada conversa fica quando a importação termina, e o que acontece com ela depois.
RSpec.describe Waha::Trazidas::Arrumar, :aggregate_failures do
  include ActiveJob::TestHelper
  include_context 'with caixa que voltou'

  let(:trazida) { trazida_em_andamento }
  let(:anteontem) { agora - 2.days }
  let(:ontem) { agora - 1.day }
  let(:contato) { contato_da_caixa }

  def recebida(codigo, hora:, **resto) = gravar(trazida, do_historico(codigo, hora: hora, **resto)).mensagem
  def nossa(codigo, hora:, **resto) = gravar(trazida, do_historico(codigo, hora: hora, nossa: true, **resto)).mensagem

  # A conversa que já existia, com a última fala antes da queda.
  def conversa_antiga(status: :resolved, **atributos)
    travel_to(caiu - 1.day) { conversa_da_caixa(contato, status: status, agent_last_seen_at: caiu - 1.day, **atributos) }.tap do |conversa|
      conversa.update_columns(last_activity_at: caiu - 1.day, waiting_since: nil, status: status) # rubocop:disable Rails/SkipsModelValidations
    end
  end

  describe 'conversa que nasceu na importação' do
    it 'respondida: resolvida, vista e com a data da última mensagem' do
      recebida('A1', hora: anteontem)
      nossa('A2', hora: ontem)

      expect(terminar(trazida)).to have_attributes(situacao: 'pronta', sem_resposta: 0)
      expect(caixa.conversations.sole).to have_attributes(status: 'resolved', last_activity_at: ontem, agent_last_seen_at: ontem,
                                                          first_reply_created_at: ontem, waiting_since: nil)
      expect(caixa.conversations.sole.unread_incoming_messages.count).to eq(0)
    end

    it 'sem resposta: aberta e não lida só no que ficou esperando, sem contar espera antiga nem avisar ninguém' do
      nossa('B1', hora: anteontem)
      recebida('B2', hora: ontem)
      recebida('B3', hora: ontem + 1.minute)

      expect { terminar(trazida) }.not_to change(Notification, :count)

      expect(trazida.reload).to have_attributes(situacao: 'pronta', sem_resposta: 1)
      expect(caixa.conversations.sole).to have_attributes(status: 'open', waiting_since: nil, assignee_id: nil, last_activity_at: ontem + 1.minute)
      expect(caixa.conversations.sole.unread_incoming_messages.count).to eq(2)
      expect(caixa.contacts.sole.last_activity_at).to eq(ontem + 1.minute)
    end

    it 'só recebidas: tudo não lido' do
      recebida('C1', hora: anteontem)
      recebida('C2', hora: ontem)
      terminar(trazida)
      expect(caixa.conversations.sole.unread_incoming_messages.count).to eq(2)
    end

    it 'contato bloqueado não abre conversa' do
      contato.update!(blocked: true)
      recebida('D1', hora: ontem)

      expect(terminar(trazida).sem_resposta).to eq(0)
      expect(caixa.conversations.sole.status).to eq('resolved')
    end
  end

  describe 'conversa que já existia' do
    it 'resolvida e respondida no período: a situação não muda' do
      conversa = conversa_antiga
      recebida('E1', hora: anteontem)
      nossa('E2', hora: ontem)
      terminar(trazida)

      expect(conversa.reload).to have_attributes(status: 'resolved', last_activity_at: ontem, agent_last_seen_at: ontem)
    end

    it 'resolvida e sem resposta: volta aberta e não lida, sem evento, sem dono novo e sem trabalho na fila' do
      conversa = conversa_antiga
      recebida('F1', hora: ontem)
      trazida.reload.encerrar!('pronta')
      eventos = []
      allow(Rails.configuration.dispatcher).to receive(:dispatch) { |nome, *| eventos << nome }

      expect { described_class.new(trazida.reload).perform }.not_to have_enqueued_job

      expect(eventos).to be_empty
      expect(conversa.reload).to have_attributes(status: 'open', assignee_id: nil, waiting_since: nil)
      expect(conversa.unread_incoming_messages.count).to eq(1)
      expect(conversa.messages.activity).to be_empty
    end

    it 'adiada ou com o robô: fica como está, mesmo sem resposta' do
      conversa = conversa_antiga(status: :snoozed)
      recebida('G1', hora: ontem)

      expect(terminar(trazida).sem_resposta).to eq(1)
      expect(conversa.reload.status).to eq('snoozed')
    end

    it 'ativa hoje: não sai do lugar na lista, e a espera e o visto de hoje ficam' do
      conversa = conversa_antiga(status: :open)
      ao_vivo(conversa, :incoming, hora: agora - 5.minutes)
      antes = conversa.reload.slice(:status, :last_activity_at, :waiting_since, :agent_last_seen_at)
      recebida('H1', hora: ontem)
      terminar(trazida)

      expect(conversa.reload.slice(:status, :last_activity_at, :waiting_since)).to eq(antes.except('agent_last_seen_at'))
      expect(trazida.reload.sem_resposta).to eq(0)
    end
  end

  describe 'depois' do
    before do
      conversa_antiga
      recebida('I1', hora: ontem)
      terminar(trazida)
    end

    let(:conversa) { caixa.conversations.sole }

    it 'três dias depois, o encerramento automático não fecha a conversa nem escreve ao cliente' do
      account.update!(auto_resolve_after: 60, auto_resolve_ignore_waiting: false, auto_resolve_message: 'Encerramos por falta de resposta')
      travel_to(agora + 3.days)

      [false, true].each do |ignorar|
        account.update!(auto_resolve_ignore_waiting: ignorar)
        expect { Conversations::ResolutionJob.perform_now(account: account) }.not_to change(Message, :count)
      end

      expect(conversa.status).to eq('open')
    end

    it 'quando o cliente escreve ao vivo, a espera é dele e o encerramento volta a valer' do
      travel_to(agora + 1.hour)
      ao_vivo(conversa, :incoming, hora: agora + 1.hour)
      expect(conversa.reload).to have_attributes(status: 'open', waiting_since: agora + 1.hour)

      travel_to(agora + 3.days)
      account.update!(auto_resolve_after: 60, auto_resolve_ignore_waiting: false)
      Conversations::ResolutionJob.perform_now(account: account)
      expect(conversa.reload.status).to eq('resolved')
    end

    it 'a distribuição da caixa não entrega a conversa do histórico; com mensagem ao vivo, entrega' do
      servico = AutoAssignment::AssignmentService.new(inbox: caixa)
      expect(servico.send(:unassigned_conversations, 10).map(&:id)).to eq([])

      ao_vivo(conversa, :incoming, hora: agora + 1.minute)
      expect(servico.send(:unassigned_conversations, 10).map(&:id)).to eq([conversa.id])
    end
  end

  describe 'rodar de novo' do
    it 'com a execução anterior caída no meio, dá o mesmo resultado e guarda o "antes" uma vez só' do
      conversa = conversa_antiga
      antes = Waha::Trazidas::Retrato.de(conversa.reload)
      recebida('J1', hora: ontem)
      terminar(trazida)
      primeiro = [trazida.conversas, Waha::Trazidas::Retrato.de(conversa.reload)]

      travel_to(agora + 10.minutes)
      trazida.update!(situacao: :trazendo)
      described_class.new(trazida.reload).perform

      expect([trazida.reload.conversas, Waha::Trazidas::Retrato.de(conversa.reload)]).to eq(primeiro)
      expect(trazida).to have_attributes(situacao: 'pronta', sem_resposta: 1)
      expect(trazida.conversas[conversa.id.to_s]['antes']).to eq(antes)
    end

    it 'parou no meio e continuou: a resposta que veio depois fecha a conversa de volta, e os números somam' do
      conversa = conversa_antiga
      antes = Waha::Trazidas::Retrato.de(conversa.reload)
      recebida('K1', hora: anteontem)
      expect(terminar(trazida, 'parou')).to have_attributes(situacao: 'parou', sem_resposta: 1)
      expect(conversa.reload.status).to eq('open')

      Waha::Trazidas::Pedir.new(caixa, dono).continuar!
      Waha::Trazidas::Fila.new.perform
      expect(pedidos.last).to include(event: 'c2y_history_pull', import_id: trazida.id, after: { at: anteonthora.to_i, id: "false_#{chat}_K1" })
      expect(gravar(trazida, do_historico('K1', hora: anteontem)).nome).to eq('ja_existia')
      nossa('K2', hora: ontem)
      terminar(trazida)

      expect(trazida.reload).to have_attributes(situacao: 'pronta', trazidas: 2, ja_existiam: 1, sem_resposta: 0)
      expect(conversa.reload).to have_attributes(status: 'resolved', last_activity_at: ontem, agent_last_seen_at: ontem)
      expect(trazida.conversas[conversa.id.to_s]['antes']).to eq(antes)
    end

    it 'não mexe no que alguém mudou entre uma parte e outra' do
      conversa = conversa_antiga
      recebida('N1', hora: anteontem)
      terminar(trazida, 'parou')
      conversa.reload.update!(status: :snoozed)

      Waha::Trazidas::Pedir.new(caixa, dono).continuar!
      Waha::Trazidas::Fila.new.perform
      recebida('N2', hora: ontem)
      terminar(trazida)

      expect(conversa.reload.status).to eq('snoozed')
    end
  end

  it 'com a contagem de não lidas ligada, reconta só as conversas mexidas' do
    account.enable_features!('conversation_unread_counts')
    recebida('L1', hora: ontem)
    recontador = instance_double(Conversations::UnreadCounts::Refresher, perform: nil)
    allow(Conversations::UnreadCounts::Refresher).to receive(:new).and_return(recontador)

    terminar(trazida)

    expect(Conversations::UnreadCounts::Refresher).to have_received(:new).with(caixa.conversations.sole).once
  end

  it 'enquanto o conector ainda entrega, não faz nada' do
    recebida('M1', hora: ontem)
    described_class.new(trazida.reload).perform
    expect(trazida.reload).to have_attributes(situacao: 'trazendo', conversas: {})
  end
end
