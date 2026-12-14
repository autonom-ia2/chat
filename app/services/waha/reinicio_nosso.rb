# A WAHA reinicia a sessão que está rodando para aplicar uma configuração nova (PUT da sessão): STOPPED e STARTING em
# seguida, WORKING em segundos. A chave das ligações (Waha::Ligacoes::Chave) marca a sessão antes do pedido, porque o primeiro
# evento chega antes da resposta, e o Híbrido lê essa parada como nossa, não como queda (WhatsappHybrid::Connection#reiniciando?,
# #3748). As outras gravações de configuração (troca de proxy) ainda não marcam.
module Waha::ReinicioNosso
  CHAVE = 'waha:sessao:reinicio_nosso:%<sessao>s'.freeze
  # Mais que o reinício (2 s no motor de produção) e bem menos que a carência do aviso de queda (5 min).
  DURA = 60

  module_function

  def marcar!(sessao)
    ::Redis::Alfred.setex(format(CHAVE, sessao: sessao), '1', DURA)
  end

  # Sem Redis, não há reinício conhecido: o estado real do motor vale e o aviso de queda segue o caminho de sempre.
  def ativo?(sessao)
    ::Redis::Alfred.exists?(format(CHAVE, sessao: sessao))
  rescue ::Redis::BaseError
    false
  end
end
