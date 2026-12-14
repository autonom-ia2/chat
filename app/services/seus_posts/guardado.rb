# As leituras da Meta que SeusPosts::Leitura guarda: por CACHE_TTL, e a última boa por ULTIMA_BOA_TTL. Com `atualizar`
# (#3317), lê de novo antes do prazo, no máximo uma vez a cada RELEITURA.
module SeusPosts::Guardado
  CACHE_TTL = 15.minutes
  ULTIMA_BOA_TTL = 1.day
  # Depois de uma falha sem leitura boa guardada, a próxima tentativa espera um pouco (limite de uso da Meta).
  FALHA_TTL = 2.minutes
  RELEITURA = 30.seconds

  private

  # Meta fora ou passou do tempo: a última leitura boa, marcada `stale`; sem ela, a falha sobe e a próxima tentativa
  # espera FALHA_TTL.
  def guardado(chave, tambem: [], atualizar: false, &)
    chave = self.class.chave(@account.id, chave)
    lido = Rails.cache.read(chave)
    return lido if lido && !(atualizar && vez_de_reler?(chave, lido))

    ler_na_meta(chave, tambem, &)
  rescue Crm::MetaAds::Organico::Indisponivel => e
    marcar_falha(chave, e.codigo)
    ultima = Rails.cache.read("#{chave}:ultima")
    return ultima.merge(stale: true) if ultima

    raise
  end

  # Falha da Meta (limite de uso, fora do ar): a próxima tentativa espera, com ou sem cópia antiga para servir. O nosso
  # teto de tempo ('tempo') não é falha da Meta: quem pedir `atualizar` de novo lê de novo. 'espera' já é a espera.
  def marcar_falha(chave, codigo)
    if codigo == Meta::AdsGraphClient::Prazo::TEMPO
      Rails.cache.delete("#{chave}:relendo")
    elsif codigo != 'espera'
      Rails.cache.write("#{chave}:falha", true, expires_in: FALHA_TTL)
    end
  end

  # Só o que veio ok fica guardado: "Libere…" lê de novo na próxima vez. Quem pede `tambem` guarda também outros
  # estados por CACHE_TTL, nunca como última boa ("esperando você" sem permissão não chama a Meta a cada lista).
  def ler_na_meta(chave, tambem)
    raise Crm::MetaAds::Organico::Indisponivel.new('falhou há pouco', codigo: 'espera') if falhou_ha_pouco?(chave)

    yield.tap do |dados|
      if dados[:status] == 'ok'
        Rails.cache.write(chave, dados, expires_in: CACHE_TTL)
        Rails.cache.write("#{chave}:ultima", dados, expires_in: ULTIMA_BOA_TTL)
      elsif tambem.include?(dados[:status])
        Rails.cache.write(chave, dados, expires_in: CACHE_TTL)
      end
    end
  end

  # Só o primeiro pedido de cada RELEITURA vai à Meta; os outros ficam com a guardada. Se ela falhou há pouco,
  # `ler_na_meta` diz isso sem chamá-la.
  def vez_de_reler?(chave, lido)
    return false if recente?(lido)

    falhou_ha_pouco?(chave) || Rails.cache.write("#{chave}:relendo", true, unless_exist: true, expires_in: RELEITURA)
  end

  def recente?(lido)
    lido[:lidos_em].to_i > RELEITURA.ago.to_i
  end

  def falhou_ha_pouco?(chave)
    Rails.cache.exist?("#{chave}:falha")
  end
end
