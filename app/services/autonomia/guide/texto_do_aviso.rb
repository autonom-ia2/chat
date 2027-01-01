# O texto do aviso do Guia, montado SEM modelo (#935, D4): o nome da vigia e os números medidos.
#
# Quem explica e propõe é o Guia, quando a pessoa abre a conversa. Aqui só o fato, curto, no idioma
# da conta, e uma pergunta: o aviso pergunta, a pessoa decide.
class Autonomia::Guide::TextoDoAviso
  def initialize(account)
    locale = LOCALE_PREFERENCE_ALIASES.fetch(account.locale.to_s, account.locale.to_s)
    @locale = I18n.available_locales.map(&:to_s).include?(locale) ? locale : I18n.default_locale
  end

  # `sinais`: [{ vigia:, valor:, media: }]
  def do_pulso(sinais, mesmo_assunto:)
    I18n.with_locale(@locale) do
      return [linha(sinais.first), t('pergunta')].join("\n\n") if sinais.one?

      cabecalho = t(mesmo_assunto ? 'varios_mesmo_assunto' : 'varios', n: sinais.size)
      [cabecalho, sinais.map { |sinal| "- #{linha(sinal)}" }.join("\n"), t('pergunta')].join("\n\n")
    end
  end

  def resumo(adiados)
    I18n.with_locale(@locale) do
      itens = adiados.map { |aviso| "- #{(gasto_adiado(aviso) || aviso.texto).lines.first.to_s.strip.truncate(140)}" }
      [t('resumo', n: adiados.size), itens.join("\n"), t('pergunta')].join("\n\n")
    end
  end

  def passou(ficam, saem)
    I18n.with_locale(@locale) do
      [(t('vigias_suas', count: ficam.size, nomes: nomes(ficam)) if ficam.any?),
       (t('vigias_desligadas', count: saem.size, nomes: nomes(saem)) if saem.any?)].compact.join("\n\n")
    end
  end

  def canal_caiu(inbox, canal)
    I18n.with_locale(@locale) { t('canal_caiu', caixa: inbox.name, canal: canal) }
  end

  def whatsapp_api_caiu(inbox, parou)
    I18n.with_locale(@locale) { t("whatsapp_api_caiu.#{parou}", caixa: inbox.name) }
  end

  def whatsapp_oficial_sem_acesso(inbox)
    I18n.with_locale(@locale) { t('whatsapp_oficial_sem_acesso', caixa: inbox.name) }
  end

  # #3793 PR 7 (D4): cada motivo diz o passo, com o nome do botão da tela do canal. Sem motivo (o contador de falhas),
  # a caixa do Google ou da Microsoft pede para entrar de novo, como o cartão da tela.
  MOTIVOS_DO_EMAIL = %w[chave_recusada acesso_revogado login_recusado servidor_recusado envio_recusado].freeze

  def email_parado(inbox, motivo)
    motivo = 'acesso_revogado' unless MOTIVOS_DO_EMAIL.include?(motivo)
    provedor = inbox.channel.try(:microsoft?) ? 'microsoft' : 'google'
    # #3794: o endereço diz com qual conta entrar (a caixa pode ter um nome que não é o e-mail).
    I18n.with_locale(@locale) do
      t("email_parado.#{motivo}", caixa: inbox.name, email: conta_do_login(inbox),
                                  provedor: t("email_parado.provedor.#{provedor}"))
    end
  end

  def whatsapp_api_limite(inbox, estado, fim_ciclo)
    I18n.with_locale(@locale) do
      fim = fim_ciclo.to_i.positive? ? I18n.l(Time.zone.at(fim_ciclo.to_i).to_date) : '—'
      chave = estado == 'CAPPED' ? 'whatsapp_api_bloqueado' : 'whatsapp_api_perto_do_limite'
      t(chave, caixa: inbox.name, fim: fim)
    end
  end

  # Com a data estimada ("Não sei" na tela), o aviso diz que pode vencer e pede para conferir no Azure.
  def segredo_do_email_vencendo(vence_em, dias, estimado: false)
    chave = estimado ? 'segredo_do_email_pode_vencer' : 'segredo_do_email_vencendo'
    I18n.with_locale(@locale) { t(chave, count: dias, data: I18n.l(vence_em, format: t('formato_da_data'))) }
  end

  # `nome`: nil quando o gasto é de quem lê. Em reais, como na tela da Gestão de IA; sem a cotação, em dólar. A pergunta fica em
  # outro parágrafo: o resumo do dia seguinte copia só o primeiro.
  def gasto_fora_do_normal(nome, quando, dia, gasto:, normal:)
    I18n.with_locale(@locale) do
      quando = t("gasto.#{quando}", data: I18n.l(dia, format: t('gasto.formato_do_dia')))
      fato = t("gasto.#{normal ? 'fora_do_normal' : 'dia_alto'}", quem: nome || t('gasto.voce'), quando: quando, gasto: dinheiro(gasto),
                                                                  normal: dinheiro(normal.to_f))
      [fato, t('gasto.pergunta')].join("\n\n")
    end
  end

  # Alerta do proxy do WhatsApp (#1516): só nº de caixa/conta, plano e IP mascarado. `tempo`: há quanto tempo está fora (#4278).
  def whatsapp_proxy(codigo, detalhes)
    I18n.with_locale(@locale) { t("whatsapp_proxy.#{codigo}", **detalhes, tempo: tempo_fora(detalhes[:minutos])) }
  end

  private

  def tempo_fora(minutos)
    return '—' unless minutos.is_a?(Integer)

    minutos < 60 ? t('tempo_fora.minutos', count: minutos) : t('tempo_fora.horas', count: minutos / 60)
  end

  # O aviso de gasto que ficou para o resumo do dia seguinte: o "hoje" dele já passou, e fica só a data (#4085).
  def gasto_adiado(aviso)
    return unless aviso.chave.start_with?(::Autonomia::Guide::AcessoDoTurno::AVISO_DO_GASTO)

    pessoa = User.find_by(id: aviso.sinal['user_id'])
    return if pessoa.nil?

    gasto_fora_do_normal((pessoa.name unless pessoa == aviso.user), :no_dia, Date.iso8601(aviso.chave.split(':').last),
                         gasto: aviso.sinal['valor'], normal: aviso.sinal['media'])
  end

  # Só vírgula: o `to_sentence` puro cai no inglês em pt_BR.
  def nomes(vigias) = vigias.map { |vigia| "\"#{vigia.nome}\"" }.join(', ')

  # A conta com que se entra de novo, a mesma do botão da tela do canal: no Google com IMAP, o login da caixa (que pode
  # não ser o endereço dela); nos outros, o endereço.
  def conta_do_login(inbox)
    canal = inbox.channel
    login = canal.try(:imap_login) if canal.try(:provider) == 'google' && canal.try(:imap_enabled)
    login.presence || canal.try(:email).to_s
  end

  def linha(sinal)
    vigia = sinal[:vigia]
    gatilho = vigia.gatilho
    valores = { nome: vigia.nome, valor: numero(sinal[:valor]) }
    return t('linha_media', **valores, media: numero(sinal[:media]), vezes: numero(gatilho['vezes_a_media'])) if gatilho.key?('vezes_a_media')
    return t('linha_acima', **valores, limite: numero(gatilho['acima_de'])) if gatilho.key?('acima_de')

    t('linha_abaixo', **valores, limite: numero(gatilho['abaixo_de']))
  end

  def dinheiro(usd)
    taxa = ::Crm::Ai::ExchangeRate.current[:rate]
    taxa ? ::TemplateFields::Format.money(usd * taxa.to_f) : ::TemplateFields::Format.money(usd, 'US$')
  end

  def numero(valor)
    decimal = valor.to_f.round(1)
    decimal == decimal.to_i ? decimal.to_i : decimal
  end

  def t(chave, **valores)
    I18n.t("autonomia.guide.avisos.#{chave}", **valores)
  end
end
