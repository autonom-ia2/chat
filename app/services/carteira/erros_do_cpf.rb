# As tentativas que não bateram para um CPF, somadas em todas as conversas da conta (#4147). No WhatsApp a conta é do número
# (Carteira::Confirmacao#erros), e número novo custa. No site basta abrir outra conversa: sem isto, dava para testar um dado atrás do outro
# contra o mesmo CPF. Quem já foi reconhecido não passa por aqui.
#
# A tentativa entra na conta antes da conferência e sai se bateu: várias ao mesmo tempo não passam do limite. No Redis fica só um resumo
# com a chave da instalação, de que não se volta ao CPF.
class Carteira::ErrosDoCpf
  MAXIMO = 5
  # O mesmo do número: conta do último erro, e tentar durante a espera não a estica.
  PRAZO = Carteira::ClienteDoNumero::ESPERA_DOS_ERROS

  # conta: false no WhatsApp, em que nada aqui vale.
  def initialize(account, conta:)
    @account = account
    @conta = conta
  end

  # Os que ainda dá para conferir. O CPF que já errou demais fica como o que não bate: dizer que ele está bloqueado diria que ele bate.
  def livres(documentos)
    return documentos unless @conta

    documentos.reject { |documento| Redis::Alfred.get(chave(documento)).to_i >= MAXIMO }
  end

  # -> false quando já errou demais.
  def tentar?(documento)
    return true unless @conta

    chave = chave(documento)
    Redis::Alfred.with do |redis|
      total = redis.incr(chave)
      redis.expire(chave, PRAZO.to_i) if total <= MAXIMO || redis.ttl(chave).negative?
      total <= MAXIMO
    end
  end

  def nao_bateram(documentos) = documentos.each { |documento| tentar?(documento) }

  def bateu(documento)
    return unless @conta

    Redis::Alfred.with { |redis| redis.decr(chave(documento)) }
  end

  private

  def chave(documento)
    "carteira:erros_do_cpf:#{OpenSSL::HMAC.hexdigest('SHA256', Rails.application.secret_key_base, "#{@account.id}:#{documento}")}"
  end
end
