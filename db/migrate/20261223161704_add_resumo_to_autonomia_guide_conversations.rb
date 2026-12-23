# O resumo do começo de uma conversa comprida com o Guia (#4082): o que já não cabe entre as mensagens recentes.
#
# `resumo_texto`, e não `resumo`: a `Conversa` já tem um método com esse nome, o da lista do histórico.
# `resumo_ate_turno_id` diz até onde o texto cobre. Sem chave estrangeira: se o turno sair, o resumo continua valendo.
# `resumo_acesso` guarda com que permissão ele foi feito: se a pessoa perde acesso, o texto é descartado e refeito.
#
# Colunas nulas, sem valor padrão: não reescrevem a tabela. Sem índice: a leitura é pelo id da conversa.
class AddResumoToAutonomiaGuideConversations < ActiveRecord::Migration[7.2]
  def change
    change_table :autonomia_guide_conversations, bulk: true do |t|
      t.text :resumo_texto
      t.bigint :resumo_ate_turno_id
      t.jsonb :resumo_acesso
    end
  end
end
