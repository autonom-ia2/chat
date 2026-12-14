require 'rails_helper'

# #3606: criar ou editar a nota da equipe enfileira a neutralização; mudança que não toca o texto, não.
RSpec.describe Autonomia::NotaParaOAgenteListener do
  let(:listener) { described_class.instance }
  let(:account) { conta_da_fase2 }
  let(:inbox) { create(:inbox, account: account) }
  let(:conversation) { create(:conversation, account: account, inbox: inbox) }
  let(:nota) do
    create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :outgoing, private: true,
                     sender: create(:user, account: account, role: :agent), content: 'prefere a tarde')
  end

  around { |example| with_modified_env(AUTONOMIA_AGENTS_ENABLED: 'true') { example.run } }

  before { agente_que_le_notas!(inbox) }

  def evento(nome, mensagem = nota)
    Events::Base.new(nome, Time.zone.now, message: mensagem)
  end

  it 'está registrado no AsyncDispatcher' do
    expect(AsyncDispatcher.new.listeners).to include(described_class.instance)
  end

  it 'nota criada ou editada: enfileira; atualizada sem mudar o texto depois de neutralizada: nada' do
    expect { listener.message_created(evento('message.created')) }
      .to have_enqueued_job(Autonomia::Agents::NotaParaOAgenteJob).with(nota.id, kind_of(String))

    nota_neutralizada!(nota, 'O cliente prefere contato à tarde.')
    expect { listener.message_updated(evento('message.updated', nota.reload)) }
      .not_to have_enqueued_job(Autonomia::Agents::NotaParaOAgenteJob)

    nota.update!(content: 'prefere de manhã')
    expect { listener.message_updated(evento('message.updated')) }
      .to have_enqueued_job(Autonomia::Agents::NotaParaOAgenteJob).with(nota.id, kind_of(String))
  end
end
