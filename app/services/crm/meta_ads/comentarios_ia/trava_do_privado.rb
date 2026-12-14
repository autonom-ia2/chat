# frozen_string_literal: true

# Cuidar dos comentários (#3489): a trava do privado que o dono pediu. Dois toques no mesmo comentário (outra aba, outra pessoa
# da equipe) não põem dois envios na fila: o primeiro toma a trava, o segundo recebe `in_progress`. A trava vale um pouco mais
# que as tentativas do job com a Meta fora do ar passam sem acabar, e o job a solta ao terminar: recusado em segundos, o dono
# pode tocar de novo na hora, sem esperar a trava vencer.
module Crm::MetaAds::ComentariosIa::TravaDoPrivado
  DURACAO = 90.seconds

  def self.tomar?(account_id, network, comment_id)
    Rails.cache.write(chave(account_id, network, comment_id), 1, unless_exist: true, expires_in: DURACAO)
  end

  def self.soltar(account_id, network, comment_id)
    Rails.cache.delete(chave(account_id, network, comment_id))
  end

  def self.chave(account_id, network, comment_id)
    "comentarios_ia:privado_do_dono:#{account_id}:#{network}:#{comment_id}"
  end
end
