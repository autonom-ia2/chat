require 'rails_helper'
require 'rake'

# #3326 — desfazer uma importação: cada conversa volta a ser como era, e o que alguém mexeu depois fica.
RSpec.describe Waha::Trazidas::Desfazer, :aggregate_failures do
  include_context 'with caixa que voltou'

  let(:trazida) { trazida_em_andamento }
  let(:ontem) { agora - 1.day }
  let(:contato) { contato_da_caixa }
  let(:novo) { '5511900000055@c.us' }

  def conversa_antiga
    travel_to(caiu - 1.day) { conversa_da_caixa(contato, status: :resolved, agent_last_seen_at: caiu - 1.day) }
  end

  it 'apaga as trazidas, devolve a conversa que existia e some com a conversa e o contato que nasceram ali' do
    conversa = conversa_antiga
    de_antes = travel_to(caiu - 1.day) { conversa.messages.create!(account: account, inbox: caixa, message_type: :incoming, content: 'Antiga') }
    antes = Waha::Trazidas::Retrato.de(conversa.reload)
    gravar(trazida, do_historico('A1', hora: ontem))
    gravar(trazida, do_historico('A2', hora: ontem, quem: novo))
    terminar(trazida)
    trazidas = Message.importadas(trazida.id).pluck(:id)

    contagem = described_class.new(trazida).perform

    expect(contagem).to eq(mensagens: 2, conversas_devolvidas: 1, conversas_apagadas: 1, contatos_apagados: 1)
    expect(Waha::Trazidas::Retrato.de(conversa.reload)).to eq(antes)
    expect(caixa.conversations.sole.messages).to contain_exactly(de_antes)
    expect(account.contacts.where(id: contato.id).count + account.contacts.where(phone_number: '+5511900000055').count).to eq(1)
    expect(trazida.reload.situacao).to eq('desfeita')
    esquecidas = pedidos.select { |pedido| pedido[:event] == 'c2y_history_forget' }.flat_map { |pedido| pedido[:message_ids] }
    expect(esquecidas).to match_array(trazidas)
  end

  it 'a conversa em que alguém falou depois fica como está, só sem as trazidas' do
    conversa = conversa_antiga
    gravar(trazida, do_historico('B1', hora: ontem))
    terminar(trazida)
    viva = ao_vivo(conversa.reload, :incoming, hora: agora + 1.minute)
    depois = Waha::Trazidas::Retrato.de(conversa.reload)

    expect(described_class.new(trazida).perform).to include(mensagens: 1, conversas_devolvidas: 0)

    expect(conversa.reload.messages).to contain_exactly(viva)
    expect(Waha::Trazidas::Retrato.de(conversa)).to eq(depois)
  end

  it 'a conversa e o contato que nasceram ali e ganharam mensagem ao vivo ficam' do
    gravar(trazida, do_historico('C1', hora: ontem, quem: novo))
    terminar(trazida)
    viva = ao_vivo(caixa.conversations.sole, :incoming, hora: agora + 1.minute)

    described_class.new(trazida).perform

    expect(caixa.conversations.sole.messages).to contain_exactly(viva)
    expect(caixa.contacts.sole.phone_number).to eq('+5511900000055')
  end

  it 'a conversa em que alguém mexeu entre uma parte e outra da importação não é devolvida' do
    conversa = conversa_antiga
    gravar(trazida, do_historico('G1', hora: ontem - 1.day))
    terminar(trazida, 'parou')
    conversa.reload.update!(status: :snoozed)
    trazida.update!(situacao: :trazendo, desfecho: nil)
    gravar(trazida, do_historico('G2', hora: ontem))
    terminar(trazida)

    expect(described_class.new(trazida).perform).to include(mensagens: 2, conversas_devolvidas: 0)
    expect(conversa.reload.status).to eq('snoozed')
  end

  it 'o contato que nasceu ali e alguém editou ou etiquetou fica, e o que só herdou a marca também' do
    editado, etiquetado, herdou = %w[5511900000061 5511900000062 5511900000063].map do |numero|
      gravar(trazida, do_historico('H1', hora: ontem, quem: "#{numero}@c.us"))
      account.contacts.find_by!(phone_number: "+#{numero}")
    end
    terminar(trazida)
    travel_to(agora + 1.hour)
    editado.update!(name: 'Nome Corrigido')
    etiquetado.update_labels(['vip'])
    herdou.update_columns(created_at: agora - 1.year, updated_at: agora - 1.year) # rubocop:disable Rails/SkipsModelValidations

    expect(described_class.new(trazida).perform).to include(conversas_apagadas: 3, contatos_apagados: 0)
    expect(account.contacts.where(id: [editado, etiquetado, herdou]).count).to eq(3)
  end

  it 'a importação que não chegou a ser arrumada também sai inteira' do
    conversa = conversa_antiga
    antes = Waha::Trazidas::Retrato.de(conversa.reload)
    gravar(trazida, do_historico('J1', hora: ontem))
    gravar(trazida, do_historico('J2', hora: ontem, quem: novo))
    trazidas = Message.importadas(trazida.id).pluck(:id)
    trazida.reload.update!(situacao: :falhou, desfecho: 'pronta', erro: 'nao_arrumou')

    expect(described_class.new(trazida).perform).to eq(mensagens: 2, conversas_devolvidas: 0, conversas_apagadas: 1, contatos_apagados: 1)

    expect(Waha::Trazidas::Retrato.de(conversa.reload)).to eq(antes)
    expect(caixa.conversations.reload).to contain_exactly(conversa)
    expect(pedidos.select { |pedido| pedido[:event] == 'c2y_history_forget' }.flat_map { |pedido| pedido[:message_ids] }).to match_array(trazidas)
    expect(trazida.reload.situacao).to eq('desfeita')
  end

  it 'arrumada só em parte: devolve a que mudou, e a outra só perde as mensagens' do
    conversa = conversa_antiga
    outra = travel_to(caiu - 1.day) { conversa_da_caixa(contato_da_caixa(quem: novo), status: :resolved) }
    antes = [conversa, outra].map { |cada| Waha::Trazidas::Retrato.de(cada.reload) }
    gravar(trazida, do_historico('K1', hora: ontem))
    gravar(trazida, do_historico('K2', hora: ontem, quem: novo))
    terminar(trazida)
    Waha::Trazidas::Retrato.gravar!(outra.reload, antes.last)
    trazida.update!(situacao: :falhou, erro: 'nao_arrumou', conversas: trazida.conversas.slice(conversa.id.to_s))

    expect(described_class.new(trazida).perform).to eq(mensagens: 2, conversas_devolvidas: 1, conversas_apagadas: 0, contatos_apagados: 0)
    expect([conversa, outra].map { |cada| Waha::Trazidas::Retrato.de(cada.reload) }).to eq(antes)
  end

  it 'em andamento, não desfaz; se o conector não responde, nada é apagado' do
    gravar(trazida, do_historico('D1', hora: ontem))
    expect { described_class.new(trazida.reload).perform }.to raise_error(described_class::EmAndamento)

    terminar(trazida)
    allow(Waha::RichNative::MessageActionTrigger).to receive(:new).and_raise(SafeFetch::Error)
    expect { described_class.new(trazida).perform }.to raise_error(SafeFetch::Error)
    expect([Message.importadas(trazida.id).count, trazida.reload.situacao]).to eq([1, 'pronta'])
  end

  it 'depois de desfeita, o período volta a ser oferecido e pode ser trazido de novo' do
    gravar(trazida, do_historico('E1', hora: ontem))
    terminar(trazida)
    expect(Waha::Trazidas::Oferta.new(caixa).json).to include(queda: nil)

    described_class.new(trazida).perform

    expect(Waha::Trazidas::Oferta.new(caixa).json).to include(queda: { de: caiu.to_i, ate: voltou.to_i }, trazida: nil)
    de_novo = trazida_em_andamento
    expect(gravar(de_novo, do_historico('E1', hora: ontem)).nome).to eq('criada')
  end

  describe 'a tarefa' do
    let(:tarefa) { Rake::Task['waha:trazida_desfazer'] }

    before do
      Rails.application.load_tasks unless Rake::Task.task_defined?('waha:trazida_desfazer')
      gravar(trazida, do_historico('F1', hora: ontem, texto: 'Texto do cliente'))
      terminar(trazida)
      tarefa.reenable
    end

    def rodar(**ambiente)
      niveis = [Rails.logger, ActiveRecord::Base.logger].compact.uniq.index_with(&:level)
      argumentos = ActiveJob::Base.log_arguments
      with_modified_env(TRAZIDA_ID: trazida.id.to_s, **ambiente) { tarefa.invoke }
    ensure
      niveis.each { |logger, nivel| logger.level = nivel }
      ActiveJob::Base.log_arguments = argumentos
    end

    it 'sem APPLY=1 só mostra o que faria, sem nome, telefone nem texto' do
      expect { rodar }.to output(/trazida=#{trazida.id} .*mensagens=1 conversas=1\n  nada foi gravado/).to_stdout
      expect(Message.importadas(trazida.id).count).to eq(1)
    end

    it 'com APPLY=1 desfaz' do
      expect { rodar(APPLY: '1') }.to output(/mensagens=1/).to_stdout
      expect(trazida.reload.situacao).to eq('desfeita')
    end
  end
end
