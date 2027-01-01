# Qual IP o número recebe (#1516), incluído em WhatsappProxy::Assigner: o da própria conta com vaga, senão um livre. Só leitura.
# `others`: as atribuições dos outros números; `in_engine`: [nome, host] das outras sessões do motor.
module WhatsappProxy::IpChoice
  SAO_PAULO_NAMES = %w[saopaulo saopaolo].freeze

  private

  def pick(owner, pool, others, in_engine)
    account_ip_with_room(owner, pool, others, in_engine) || free_ip(pool, others, in_engine)
  end

  # IP da própria conta (mesmo plano) com menos de N números; o mais cheio primeiro, para usar menos IPs. Fora: IP que
  # o motor mostra numa sessão que não é desta conta neste IP (proxy posto à mão sem registro).
  def account_ip_with_room(owner, pool, others, in_engine)
    mine = others.where(account_id: owner.account_id, pool: pool.name)
    counts = mine.group(:proxy_address).count
    known = mine.pluck(:session_name, :proxy_address)
    foreign = in_engine.reject { |pair| known.include?(pair) }.map(&:last)
    max = WhatsappProxy::Assignment.max_numbers_per_ip
    pool.candidates.select { |proxy| counts.fetch(proxy.address, max) < max && foreign.exclude?(proxy.address) }
        .max_by { |proxy| [counts[proxy.address], proxy.address] }
  end

  # Entre os livres, o que já respondeu nesta rodada sai na frente: IPs mortos costumam vir em sequência.
  def free_ip(pool, others, in_engine)
    free_ips(pool, others, in_engine).min_by { |proxy| [probe(pool).answers?(proxy) ? 0 : 1, sao_paulo?(proxy) ? 0 : 1, proxy.id] }
  end

  def free_ips(pool, others, in_engine)
    taken = others.distinct.pluck(:proxy_address) + in_engine.map(&:last)
    pool.candidates.reject { |proxy| taken.include?(proxy.address) }
  end

  # IPs livres testados junto com o escolhido, para haver outro pronto se ele não responder. Ao acaso, São Paulo primeiro.
  def extras(session_name, pool, in_engine, chosen)
    others = WhatsappProxy::Assignment.where.not(session_name: session_name)
    free_ips(pool, others, in_engine).reject { |proxy| proxy.address == chosen.address || probe(pool).known?(proxy) }
                                     .sort_by { |proxy| [sao_paulo?(proxy) ? 0 : 1, rand] }.first(@pace[:extras])
  end

  # A Webshare escreve "Sao Paulo", "Sao Paolo" ou "São Paulo".
  def sao_paulo?(proxy)
    SAO_PAULO_NAMES.include?(ActiveSupport::Inflector.transliterate(proxy.city_name).downcase.delete(' '))
  end
end
