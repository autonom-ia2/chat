# == Schema Information
#
# Table name: autonomia_agent_events
#
#  id                      :bigint           not null, primary key
#  answered_from_knowledge :boolean          default(FALSE), not null
#  confidence              :float
#  event_type              :integer          not null
#  handoff_reason          :string
#  metadata                :jsonb            not null
#  model                   :string
#  used_entry_ids          :jsonb            not null
#  created_at              :datetime         not null
#  account_id              :bigint           not null
#  autonomia_agent_id      :bigint           not null
#  conversation_id         :bigint
#  message_id              :bigint
#
# Indexes
#
#  idx_autonomia_events_agent_created                  (autonomia_agent_id,created_at)
#  idx_autonomia_events_agent_type                     (autonomia_agent_id,event_type)
#  idx_autonomia_events_conversation                   (conversation_id) WHERE (conversation_id IS NOT NULL)
#  idx_autonomia_events_message                        (message_id)
#  idx_autonomia_events_used_entry_ids                 (used_entry_ids) USING gin
#  index_autonomia_agent_events_on_account_id          (account_id)
#  index_autonomia_agent_events_on_autonomia_agent_id  (autonomia_agent_id)
#
# Foreign Keys
#
#  fk_rails_...  (account_id => accounts.id)
#  fk_rails_...  (autonomia_agent_id => autonomia_agents.id)
#
module Autonomia
  module Agents
    # Fase F — evento ADITIVO de operação (replied/handed_off). Imutável (só created_at).
    # Guarda apenas métricas seguras: confidence, answered_from_knowledge e um motivo de
    # handoff CURADO/truncado pelo EventLogger. NUNCA contém instruction/scaffold/prompt.
    class AgentEvent < ApplicationRecord
      self.table_name = 'autonomia_agent_events'

      belongs_to :agent, class_name: 'Autonomia::Agents::Agent', foreign_key: :autonomia_agent_id
      belongs_to :account

      # skipped_* (#284 · Entrega 2a): a porta de engajamento passou a conversa direto para humanos
      # sem responder (fora do público-alvo / fora do horário). Contam como handoff na aba Desempenho.
      # skipped_escolhas_incompletas (#380): o Agente de Cotação não montou o prompt porque a chave
      # `agente_de_cotacao` do config está presente e incompleta (escrita fora do Builder); o turno ficou
      # mudo e a conversa NÃO foi passada a humanos — por isso não entra em HANDOFF_TYPES.
      # parado_sem_onde_trabalhar (#1366): saiu o último vínculo de caixa e o agente parou sozinho. Sem conversa; só
      # metadados (vínculo, caixa, papel).
      # consulted / consult_failed (tema 14, #1434): o principal consultou o ajudante (ou a consulta falhou ou passou do
      # teto). Gravado no AJUDANTE, com principal_id, tempo, rodadas e custo nos metadados; nunca texto.
      # skipped_assunto_atrasou (#1606): o turno esperou o assunto ser decidido, passou do teto e respondeu com o dono de
      # agora. O agente respondeu (o `replied` conta); este evento só mostra a causa, uma vez por conversa.
      # silenciado_pessoa_respondeu (#1669): uma pessoa da equipe respondeu a mensagem do cliente e a IA não respondeu
      # aquela mensagem. `message_id` aqui é a mensagem do CLIENTE do turno (não uma resposta postada); `metadata` leva
      # só a etapa (`antes_da_ia`, `na_entrega`, `pedaco_<n>`). Nunca nome nem texto. Uma vez por mensagem do cliente.
      # skipped_recuperada_tarde / skipped_recuperacao_falhou / skipped_recuperacao_acordar_falhou /
      # skipped_recuperacao_passagem_falhou / skipped_recuperada_so_contexto (#1489): a recuperação da "mensagem não
      # suportada" do WhatsApp não terminou em resposta da IA (Operate::NaoSuportada, Operate::RecoveredHeaderNote).
      # skipped_mensagem_sem_suporte (#1709): a mensagem do cliente do turno é a bolha "abra no celular" (`is_unsupported`)
      # da caixa WAHA com a flag `whatsapp_rich_native`; a IA não responde. `message_id` é essa mensagem. Uma vez por
      # mensagem. O número é o valor gravado: nunca reaproveitar (10 a 14 são do #1489).
      # skipped_mensagem_apagada (#1709): o turno do cliente tinha só mensagem apagada por ele; a IA não responde.
      # skipped_escolha_retirada (#1709): o turno tinha só voto/resposta ao convite que o cliente retirou ou trocou dentro
      # do debounce; a IA não responde.
      # avisou_que_chama_alguem (#2154, flag `agente_so_informa`): a instrução mandou passar (`should_handoff`), o agente
      # respondeu o que ela diz e SEGUIU atendendo; quem decide passar é a IA de Atribuição. Não é handoff: o `replied`
      # conta o atendimento. Gravado quando a fala sai (a mensagem única ou o 1º pedaço); `message_id`: essa mensagem;
      # `handoff_reason`: o código.
      # atribuicao_nao_avaliou (#2154): depois do aviso, a IA de Atribuição não avaliou; `metadata.motivo` diz por quê
      # (sem_card, sem_passagem, pipeline_ai_disabled, credentials_missing...). Ninguém foi chamado: precisa aparecer.
      # skipped_pessoa_proxima (#4009): quem escreve é próximo do dono e a conversa é pessoal (ou a IA não soube dizer); o
      # agente não respondeu e passou a quem marcou.
      # seguro_com_a_equipe (#4148): cada passo da pergunta sobre o seguro que a equipe resolve (Carteira::ComAEquipe). `message_id`: a
      # pergunta do cliente; `metadata`: só rótulos e ids.
      enum :event_type, { replied: 0, handed_off: 1, skipped_audience: 2, skipped_schedule: 3,
                          skipped_escolhas_incompletas: 4, parado_sem_onde_trabalhar: 5, consulted: 6, consult_failed: 7,
                          skipped_assunto_atrasou: 8, silenciado_pessoa_respondeu: 9, skipped_recuperada_tarde: 10,
                          skipped_recuperacao_falhou: 11, skipped_recuperacao_acordar_falhou: 12,
                          skipped_recuperacao_passagem_falhou: 13, skipped_recuperada_so_contexto: 14,
                          skipped_mensagem_sem_suporte: 15, skipped_mensagem_apagada: 16, skipped_escolha_retirada: 17,
                          avisou_que_chama_alguem: 18, atribuicao_nao_avaliou: 19, skipped_pessoa_proxima: 20,
                          seguro_com_a_equipe: 21 }

      HANDOFF_TYPES = %w[handed_off skipped_audience skipped_schedule skipped_pessoa_proxima].freeze
      # O que NÃO é atendimento: o agente nem respondeu nem passou a conversa a humanos. Um evento
      # desses existe para o corretor ver a causa do silêncio, não para a conversa contar como atendida.
      NAO_ATENDIMENTO_TYPES = %w[skipped_escolhas_incompletas parado_sem_onde_trabalhar consulted consult_failed
                                 skipped_assunto_atrasou silenciado_pessoa_respondeu skipped_recuperada_tarde
                                 skipped_recuperacao_falhou skipped_recuperacao_acordar_falhou
                                 skipped_recuperacao_passagem_falhou skipped_recuperada_so_contexto
                                 skipped_mensagem_sem_suporte skipped_mensagem_apagada skipped_escolha_retirada
                                 avisou_que_chama_alguem atribuicao_nao_avaliou seguro_com_a_equipe].freeze
      # Tema 14: os eventos do ajudante (consultado por outro agente, nunca dono da conversa).
      AJUDANTE_TYPES = %w[consulted consult_failed].freeze

      scope :in_range, ->(from, to) { where(created_at: from..to) }
      # Tudo que tirou a conversa do agente: handoff sinalizado/CRM + passadas direto pela porta.
      scope :handoffs, -> { where(event_type: HANDOFF_TYPES) }
      # As conversas que o agente de fato tocou (respondeu ou passou a humanos) — o universo de
      # "atendidas" na aba Desempenho. Sem isto, a Lia muda por escolhas incompletas apareceria como
      # "Conversas atendidas: N" para o corretor, e o número mentiria (#380, rodada 4).
      scope :atendimentos, -> { where.not(event_type: NAO_ATENDIMENTO_TYPES) }
    end
  end
end
