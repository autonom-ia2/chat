# #3793 (PR 4): descobre o provedor pelo endereço de e-mail, para a tela pedir só a senha (ou mostrar o botão do Google
# ou da Microsoft). A cascata, na ordem:
# 1. domínio conhecido (gmail.com, hotmail.com...);
# 2. o servidor de entrada (MX) do domínio na nossa lista (EmailConexao::Provedores);
# 3. atrás de um filtro de segurança, a pista do SPF (Microsoft ou Google);
# 4. a configuração que o domínio publica, depois a base do Thunderbird (pelo domínio e pelo domínio do MX);
# 5. os registros SRV;
# 6. o palpite no servidor do próprio site, com confiança baixa.
# A lista vem antes da rede: é ela que conhece os provedores brasileiros e não custa nenhuma ida à internet.
# O resultado depende só do domínio e fica guardado por um dia; quando o DNS não responde, nada é guardado.
class EmailConexao::Descoberta
  VALIDADE = 1.day
  # Quando alguma etapa caiu por falha de rede, a resposta vale só por pouco tempo: a próxima pessoa tenta de novo.
  VALIDADE_INCOMPLETA = 10.minutes
  # Teto da cascata inteira, para o pedido não prender o servidor: cada etapa confere o relógio antes de começar.
  PRAZO = 8
  SEM_DNS = { situacao: 'indisponivel' }.freeze
  # O que o Addressable lança com um domínio que não vira ASCII.
  NAO_CONVERTE = [ArgumentError, Encoding::CompatibilityError, Addressable::IDNA::PunycodeBigOutput,
                  Addressable::IDNA::PunycodeBadInput, Addressable::IDNA::PunycodeOverflow].freeze

  # Nome de servidor ou domínio em ASCII: rótulos de letras, números e hífen, sem hífen nas pontas.
  def self.nome_de_servidor?(nome)
    return false if nome.blank? || nome.length > 253

    rotulos = nome.split('.', -1)
    rotulos.size >= 2 && rotulos.all? { |rotulo| rotulo?(rotulo) }
  end

  def self.rotulo?(rotulo)
    rotulo.length.between?(1, 63) && !rotulo.start_with?('-') && !rotulo.end_with?('-') &&
      rotulo.each_char.all? { |letra| ('a'..'z').cover?(letra) || ('0'..'9').cover?(letra) || letra == '-' }
  end

  def initialize(email, dns: EmailCampaigns::Dns::MailRouteResolver.new, autoconfig: EmailConexao::Autoconfig.new)
    @email = email.to_s.strip.downcase
    @dns = dns
    @autoconfig = autoconfig
  end

  def call
    return { situacao: 'email_invalido' } unless dominio

    guardado = Rails.cache.read(chave)
    return guardado if guardado

    @limite = Process.clock_gettime(Process::CLOCK_MONOTONIC) + PRAZO
    resultado = descobrir
    registrar(resultado)
    guardar(resultado) unless resultado == SEM_DNS
    resultado
  end

  private

  def guardar(resultado)
    incompleta = @incompleta || @autoconfig.falhou?
    Rails.cache.write(chave, resultado, expires_in: incompleta ? VALIDADE_INCOMPLETA : VALIDADE)
  end

  # A consulta ao DNS, anotando quando ele não respondeu (a resposta vazia, então, não é definitiva).
  def consultar(nome, tipo)
    resposta = @dns.call(nome, tipo)
    @incompleta = true unless %i[ok nxdomain].include?(resposta[:status])
    resposta
  end

  # Passou do prazo: a etapa não começa, e a resposta não é guardada como definitiva.
  def sem_tempo?
    return false if Process.clock_gettime(Process::CLOCK_MONOTONIC) < @limite

    @incompleta = true
  end

  def dominio
    return @dominio if defined?(@dominio)

    local, arroba, resto = @email.rpartition('@')
    ascii = para_ascii(resto) if arroba.present? && local.present? && local.length <= 64
    @dominio = self.class.nome_de_servidor?(ascii) ? ascii : nil
  end

  # Domínio com acento (ex.: padaria-são-jorge.com.br) vira a forma que o DNS entende.
  def para_ascii(nome)
    Addressable::IDNA.to_ascii(nome)
  rescue *NAO_CONVERTE
    nil
  end

  def chave
    "email_conexao:descoberta:v1:#{dominio}"
  end

  def descobrir
    id, provedor = EmailConexao::Provedores.pelo_dominio(dominio)
    provedor ? achou(id, provedor, 'dominio', conta: 'pessoal') : pelo_dns
  end

  def pelo_dns
    mx = consultar(dominio, :MX)
    return SEM_DNS unless %i[ok nxdomain].include?(mx[:status])

    # O nome vem de fora: só passa nome de servidor que faz sentido (o MX nulo "." some aqui).
    hosts = mx[:records].sort_by(&:first).map { |_preferencia, host| host.downcase.delete_suffix('.') }
                        .select { |host| self.class.nome_de_servidor?(host) }
    return { situacao: 'sem_email', motivo: mx[:status] == :nxdomain ? 'dominio_nao_existe' : 'sem_mx' } if hosts.empty?

    pelos_servidores(hosts)
  end

  def pelos_servidores(hosts)
    return { situacao: 'so_repassa' } if EmailConexao::Provedores.so_repassa?(hosts)

    pelo_mx(hosts) || pelo_spf(hosts) || pela_rede(hosts) || pelo_srv || palpite(hosts) || nao_achou(hosts)
  end

  def pelo_mx(hosts)
    id, provedor, sufixo = EmailConexao::Provedores.pelo_mx(hosts)
    conta = EmailConexao::Provedores.pessoal?(hosts) ? 'pessoal' : 'empresa'
    provedor && achou(id, provedor, 'mx', sufixo: sufixo, conta: conta)
  end

  def pelo_spf(hosts)
    return unless EmailConexao::Provedores.filtro?(hosts)

    spf = consultar(dominio, :TXT)[:records].find { |texto| texto.start_with?('v=spf1') }
    id = spf.to_s.split.filter_map { |termo| EmailConexao::Provedores::PISTAS_DO_SPF[termo.delete_prefix('+').delete_prefix('include:')] }.first
    id && achou(id, EmailConexao::Provedores::LISTA.fetch(id), 'spf', conta: 'empresa')
  end

  def pela_rede(hosts)
    tentativas(hosts).each do |etapa, tentativa|
      break if sem_tempo?

      config = tentativa.call
      return achou_na_rede(config, etapa) if config
    end
    nil
  end

  def tentativas(hosts)
    base = base_do_mx(hosts.first)
    tentativas = [['autoconfig', -> { @autoconfig.do_dominio(dominio) }], ['thunderbird', -> { @autoconfig.do_thunderbird(dominio) }]]
    return tentativas if base.nil? || base == dominio

    tentativas + [['thunderbird', -> { @autoconfig.do_thunderbird(base, dominio) }], ['autoconfig', -> { @autoconfig.do_dominio(base, dominio) }]]
  end

  def base_do_mx(host)
    PublicSuffix.domain(host)
  rescue PublicSuffix::Error
    nil
  end

  # RFC 6186 e 8314: IMAP com TLS direto, e o envio com TLS direto (465) ou com STARTTLS (587).
  def pelo_srv
    return if sem_tempo?

    entrada = srv("_imaps._tcp.#{dominio}", 'ssl')
    saida = entrada && (srv("_submissions._tcp.#{dominio}", 'ssl') || srv("_submission._tcp.#{dominio}", 'starttls'))
    return unless saida

    resultado(entrada: 'senha', confianca: 'media', etapa: 'srv', servidores: [EmailConexao::Provedores.servidor(entrada, saida)])
  end

  def srv(nome, seguranca)
    _prioridade, _peso, porta, alvo = consultar(nome, :SRV)[:records].min_by(&:first)
    alvo = alvo.to_s.downcase.delete_suffix('.')
    EmailConexao::Provedores.ponto(alvo, porta, seguranca) if self.class.nome_de_servidor?(alvo) && porta.to_i.between?(1, 65_535)
  end

  # O e-mail fica no servidor do próprio site (cPanel e afins): o teste de login confere qual nome responde.
  def palpite(hosts)
    proprio = hosts.find { |host| EmailConexao::Provedores.termina_em?(host, dominio) }
    return unless proprio

    servidores = [proprio, "mail.#{dominio}"].uniq.map do |host|
      EmailConexao::Provedores.servidor(EmailConexao::Provedores.ponto(host, 993, 'ssl'), EmailConexao::Provedores.ponto(host, 465, 'ssl'))
    end
    resultado(provedor: 'proprio', entrada: 'senha', confianca: 'baixa', etapa: 'palpite', servidores: servidores)
  end

  def nao_achou(hosts)
    { situacao: 'nao_achou', avisos: EmailConexao::Provedores.filtro?(hosts) ? %w[filtro_de_seguranca] : [] }
  end

  def achou(id, provedor, etapa, sufixo: nil, conta: nil)
    achado = resultado(provedor: id, nome: provedor[:nome], entrada: provedor[:entrada], confianca: provedor[:confianca], etapa: etapa,
                       servidores: EmailConexao::Provedores.servidores(provedor, sufixo) || [], avisos: provedor[:avisos] || [])
    %w[google microsoft].include?(provedor[:entrada]) ? achado.merge(conta: conta) : achado
  end

  def achou_na_rede(config, etapa)
    resultado(nome: config[:nome], entrada: 'senha', confianca: 'media', etapa: etapa, servidores: [config[:servidor]])
  end

  # O achado sempre com as mesmas chaves: situacao, provedor, nome, entrada, confianca, etapa, servidores e avisos.
  def resultado(campos)
    { situacao: 'achou', provedor: nil, nome: nil }.merge(campos).reverse_merge(avisos: [])
  end

  # Medida do acerto: qual etapa achou. Se o login passou, o PR 8 registra ao salvar a caixa. Sem o endereço da pessoa.
  def registrar(achado)
    Rails.logger.info("[email_descoberta] situacao=#{achado[:situacao]} etapa=#{achado[:etapa]} provedor=#{achado[:provedor]}")
  end
end
