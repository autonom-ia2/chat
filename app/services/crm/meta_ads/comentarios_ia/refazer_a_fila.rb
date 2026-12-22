# IA cuida dos comentários (#4010): monta de novo a fila do limite por hora (EsperaDoLimite) a partir do banco, que é onde está quem
# espera. O Redis pode se perder, e um processo pode morrer entre gravar a espera e pôr a pessoa na fila: nos dois casos ela continua
# recebendo sozinha, na ordem do comentário, e não vira trabalho do dono.
#
# A varredura pergunta de 5 em 5 minutos (`precisa?`). Com o Redis de pé, a marca FEITA faz a leitura do banco acontecer a cada 10
# minutos, para quem foi gravado e não chegou a entrar na fila; sem ele, a marca também se foi, e a leitura é na hora. Uma consulta diz
# as contas com gente esperando (mesmo que o cuidado tenha sido apagado: a pessoa precisa ficar livre). Só elas são lidas, em lotes, e
# só se mexe em quem falta no Redis. A consulta varre a tabela: 55 ms com 1 milhão de linhas. Se ela crescer muito além disso, um
# índice parcial em NA_FILA resolve.
class Crm::MetaAds::ComentariosIa::RefazerAFila
  ESPERA = Crm::MetaAds::ComentariosIa::EsperaDoLimite
  FEITA = "#{ESPERA::PREFIXO}::FEITA".freeze
  FAZENDO = "#{ESPERA::PREFIXO}::FAZENDO".freeze
  CADA = 10.minutes
  # Se o job morrer no meio, a varredura pede outro depois disto.
  PRAZO = 10.minutes

  # true só para quem vai refazer.
  def self.precisa?
    ESPERA.redis { |conn| [FEITA, ESPERA::PRONTA].any? { |marca| !conn.exists?(marca) } && conn.set(FAZENDO, 1, nx: true, ex: PRAZO.to_i) }.present?
  end

  # As caixas só voltam a mandar com todos no lugar (PRONTA): é assim que a ordem do comentário vale.
  def call
    contas.each { |account_id| repor(account_id) }
    ESPERA.redis do |conn|
      conn.set(FEITA, 1, ex: CADA.to_i)
      conn.set(ESPERA::PRONTA, 1)
      conn.del(FAZENDO)
    end
    ESPERA.caixas.each { |inbox_id| ESPERA.chamar(inbox_id) }
  end

  private

  def contas
    Crm::MetaAdsCommentAction.where(action: Crm::MetaAds::ComentariosIa::Registro::NA_FILA).distinct.pluck(:account_id)
  end

  def repor(account_id)
    Crm::MetaAds::ComentariosIa::Registro.lugares_da_espera(account_id, lote: ESPERA::LOTE) do |textos|
      faltavam = ESPERA.por!(textos.map { |texto| ESPERA::Lugar.ler(texto) })
      # Quem já acabou não está mais no banco: a lista do pedido ficaria pela metade, e a tela diria um total errado.
      faltavam.select(&:de_novo).map(&:care_id).uniq.each { |care_id| ESPERA.esquecer_pedido!(care_id) }
    end
  end
end
