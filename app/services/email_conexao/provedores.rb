# #3793 (PR 4): a nossa lista de provedores, pelo domínio do e-mail ou pelo servidor de entrada (MX) do domínio.
# Na base do Thunderbird quase não há provedor brasileiro: é esta lista que resolve Hostinger, Titan, Locaweb e afins.
# Fontes e o que falta confirmar numa conta de teste: docs/email-conexao/pesquisa-provedores-br.md (fora do git) e #3793.
#
# Cada provedor diz como a pessoa entra (`entrada`):
# - `google`/`microsoft`: só pelo botão deles (OAuth);
# - `senha`: e-mail e senha;
# - `senha_de_app`: a senha comum não funciona, o provedor exige uma senha de app.
# `servidores` vem em ordem de tentativa: o teste de login (PR 8) tenta o seguinte quando o anterior falha.
module EmailConexao::Provedores
  # `login`: o usuário é o e-mail inteiro (`email`) ou só o que vem antes do @ (`parte_local`), em cada servidor.
  def self.servidor(entrada, saida, login: 'email', login_da_saida: login)
    { entrada: entrada.merge(login: login).freeze, saida: saida.merge(login: login_da_saida).freeze }.freeze
  end

  def self.ponto(endereco, porta, seguranca)
    { endereco: endereco, porta: porta, seguranca: seguranca }.freeze
  end

  LISTA = {
    'google' => {
      nome: 'Google', entrada: 'google', confianca: 'alta',
      dominios: %w[gmail.com googlemail.com], mx: %w[google.com googlemail.com]
    },
    'microsoft' => {
      nome: 'Microsoft', entrada: 'microsoft', confianca: 'alta',
      dominios: %w[outlook.com outlook.com.br hotmail.com hotmail.com.br live.com msn.com], mx: %w[protection.outlook.com]
    },
    # help.yahoo.com (SLN4075) e support.apple.com (HT202304): os dois exigem senha de app.
    'yahoo' => {
      nome: 'Yahoo', entrada: 'senha_de_app', confianca: 'alta',
      dominios: %w[yahoo.com yahoo.com.br ymail.com rocketmail.com], mx: %w[yahoodns.net],
      servidores: [servidor(ponto('imap.mail.yahoo.com', 993, 'ssl'), ponto('smtp.mail.yahoo.com', 465, 'ssl'))]
    },
    'icloud' => {
      nome: 'iCloud', entrada: 'senha_de_app', confianca: 'alta',
      dominios: %w[icloud.com me.com mac.com], mx: %w[mail.icloud.com],
      servidores: [servidor(ponto('imap.mail.me.com', 993, 'ssl'), ponto('smtp.mail.me.com', 587, 'starttls'))]
    },
    'hostinger' => {
      nome: 'Hostinger', entrada: 'senha', confianca: 'alta', mx: %w[hostinger.com],
      servidores: [servidor(ponto('imap.hostinger.com', 993, 'ssl'), ponto('smtp.hostinger.com', 465, 'ssl'))]
    },
    # O MX titan.email não separa o Titan vendido pela GoDaddy, que usa os servidores dela (GoDaddy help 32204).
    'titan' => {
      nome: 'Titan', entrada: 'senha', confianca: 'media', mx: %w[titan.email], avisos: %w[apps_de_terceiros],
      servidores: [servidor(ponto('imap.titan.email', 993, 'ssl'), ponto('smtp.titan.email', 465, 'ssl')),
                   servidor(ponto('imap.secureserver.net', 993, 'ssl'), ponto('smtpout.secureserver.net', 465, 'ssl'))]
    },
    'locaweb' => {
      nome: 'Locaweb', entrada: 'senha', confianca: 'alta', mx: %w[locaweb.com.br],
      servidores: [servidor(ponto('email-ssl.com.br', 993, 'ssl'), ponto('email-ssl.com.br', 465, 'ssl'))]
    },
    # As duas stacks enviam de fora do Brasil (us-east-1): a KingHost exige o SMTP internacional, ativado no painel dela.
    'kinghost' => {
      nome: 'KingHost', entrada: 'senha', confianca: 'media', mx: %w[kinghost.net], avisos: %w[smtp_internacional],
      servidores: [servidor(ponto('imap.kinghost.net', 993, 'ssl'), ponto('smtpi.kinghost.net', 465, 'ssl'))]
    },
    'kinghost_revenda' => {
      nome: 'KingHost', entrada: 'senha', confianca: 'media', mx: %w[uni5.net], avisos: %w[smtp_internacional],
      servidores: [servidor(ponto('imap.uni5.net', 993, 'ssl'), ponto('smtpi.uni5.net', 465, 'ssl'))]
    },
    # A Umbler recusa a 465: o envio é só pela 587.
    'umbler' => {
      nome: 'Umbler', entrada: 'senha', confianca: 'alta', mx: %w[umbler.com umbler.in umbler.com.br umbler.co.uk],
      servidores: [servidor(ponto('imap.umbler.com', 993, 'ssl'), ponto('smtp.umbler.com', 587, 'starttls'))]
    },
    # No UOL Host o IMAP é ligado caixa por caixa, no painel.
    'uol_host' => {
      nome: 'UOL Host', entrada: 'senha', confianca: 'media', mx: %w[uhserver.com], avisos: %w[ligar_imap],
      servidores: [servidor(ponto('imap.uhserver.com', 993, 'ssl'), ponto('smtps.uhserver.com', 465, 'ssl'))]
    },
    'uol_host_premium' => {
      nome: 'UOL Host', entrada: 'senha', confianca: 'media', mx: %w[suite.uol],
      servidores: [servidor(ponto('imap.suite.uol', 993, 'ssl'), ponto('smtp.suite.uol', 587, 'starttls'))]
    },
    # O MX diz o datacenter, e os servidores seguem o mesmo domínio. Organização paga usa o "pro"; o tipo de conta não
    # sai do DNS, então o "pro" vem primeiro e o comum depois (escolha nossa, não regra do Zoho).
    'zoho' => {
      nome: 'Zoho', entrada: 'senha', confianca: 'media', mx: %w[zoho.com zoho.eu zoho.in zoho.com.au zoho.jp zohocloud.ca],
      avisos: %w[ligar_imap], servidores_pelo_mx: true
    },
    'godaddy' => {
      nome: 'GoDaddy', entrada: 'senha', confianca: 'alta', mx: %w[secureserver.net],
      servidores: [servidor(ponto('imap.secureserver.net', 993, 'ssl'), ponto('smtpout.secureserver.net', 465, 'ssl'))]
    }
  }.freeze

  # Domínio próprio no Outlook.com pessoal (não é Microsoft 365 de empresa).
  MX_PESSOAIS = %w[olc.protection.outlook.com].freeze
  # O endereço só repassa para outro e-mail: não há caixa para ler.
  SO_REPASSAM = %w[mx.cloudflare.net].freeze
  # Filtro de segurança na frente do provedor: o MX mostra o filtro, e a pista do provedor fica no SPF.
  FILTROS = %w[pphosted.com ppe-hosted.com mimecast.com barracudanetworks.com].freeze
  PISTAS_DO_SPF = { 'spf.protection.outlook.com' => 'microsoft', '_spf.google.com' => 'google' }.freeze

  def self.pelo_dominio(dominio)
    LISTA.find { |_id, provedor| provedor[:dominios]&.include?(dominio) }
  end

  # O primeiro servidor de entrada (já em ordem de preferência) que bate com algum provedor da lista.
  def self.pelo_mx(hosts)
    hosts.each do |host|
      LISTA.each do |id, provedor|
        sufixo = provedor[:mx].find { |candidato| termina_em?(host, candidato) }
        return [id, provedor, sufixo] if sufixo
      end
    end
    nil
  end

  def self.termina_em?(host, sufixo)
    host == sufixo || host.end_with?(".#{sufixo}")
  end

  def self.so_repassa?(hosts)
    hosts.any? { |host| SO_REPASSAM.any? { |sufixo| termina_em?(host, sufixo) } }
  end

  def self.pessoal?(hosts)
    hosts.any? { |host| MX_PESSOAIS.any? { |sufixo| termina_em?(host, sufixo) } }
  end

  def self.filtro?(hosts)
    hosts.any? { |host| FILTROS.any? { |sufixo| termina_em?(host, sufixo) } }
  end

  def self.servidores(provedor, sufixo)
    return provedor[:servidores] unless provedor[:servidores_pelo_mx]

    ['pro', ''].map do |tipo|
      servidor(ponto("imap#{tipo}.#{sufixo}", 993, 'ssl'), ponto("smtp#{tipo}.#{sufixo}", 465, 'ssl'))
    end
  end
end
