# #3931 — os canais que não podem receber "o chat está no ar" como novidade: os criados antes de 15/12/2026. O sinal do site
# (#3687) só existe desde 14/12, então um canal antigo pode estar no ar há meses sem ter sido visto ainda, e o aviso dele
# seria falso. Dos novos, nem o que o sinal já viu é marcado: pode ter sido no site de teste de quem montou, e o aviso do site
# de verdade se perderia. Só a data do aviso muda; updated_at fica como está. Rodar de novo não muda nada.
class MarcarCanaisDeSiteQueJaEstavamNoAr < ActiveRecord::Migration[7.2]
  def up
    # Seguro: um UPDATE só de dados, sem DDL, numa tabela pequena (uma linha por chat de site). Trava só as linhas marcadas,
    # e só enquanto grava.
    safety_assured do
      execute <<~SQL.squish
        UPDATE channel_web_widgets
        SET site_aviso_no_ar_em = CURRENT_TIMESTAMP AT TIME ZONE 'UTC'
        WHERE site_aviso_no_ar_em IS NULL AND created_at < '2026-12-15 00:00:00'
      SQL
    end
  end

  # As marcas saem junto com a coluna, na migration anterior. Limpar aqui apagaria também as dos avisos que já saíram.
  def down; end
end
