# O que todo leitor de campanha do cartão responde. Cada um diz de onde tira; aqui fica como se escreve para a pessoa.
class Autonomia::Guide::CartaoDaCampanha::Leitura
  # Os campos do cliente no texto da mensagem e nas variáveis do modelo, pelo nome que o catálogo da plataforma já dá.
  CAMPOS_DO_CLIENTE = { 'contact.name' => 'cliente.nome', 'contact.first_name' => 'cliente.primeiro_nome',
                        'contact.company' => 'empresa_cliente.nome' }.freeze

  def initialize(account:, acao:, id:, valores:)
    @account = account
    @acao = acao
    @id = id
    @valores = valores
  end

  def existe? = true
  def assunto = nil
  def mensagem = nil
  def assina = nil
  def contados = []

  private

  def texto(chave, **valores) = I18n.t("autonomia.guide.campanha.#{chave}", **valores)

  # "Vendas (WhatsApp Oficial)": o nome que a conta deu à caixa e o que ela é.
  def caixa_e_canal(caixa, tipo) = caixa && "#{caixa.name} (#{texto("canais.#{tipo}")})"

  def agora = texto('agora')

  # Hora vazia ou que já passou sai assim que confirmar. A hora é a da conta.
  def quando_sai(hora)
    return agora if hora.blank? || hora <= Time.current

    hora.in_time_zone(fuso).strftime(texto('formato_da_hora'))
  end

  def fuso = ::Crm::Timezone::Resolver.new(account: @account).zone_or_default

  # As etiquetas do público desta conta e quantas pessoas podem receber. O número é o de agora: o público é lido no envio.
  def pelas_etiquetas(publico, caixa: nil)
    itens = em_lista(publico).grep(Hash).map(&:with_indifferent_access)
    ids = itens.filter_map { |item| item[:id] if item[:type] == 'Label' }
    titulos = @account.labels.where(id: ids).order(:title).pluck(:title)
    return texto('sem_etiqueta') if titulos.empty?

    nomes = titulos.to_sentence(two_words_connector: texto('ou'), last_word_connector: texto('ou'))
    texto('etiquetas', count: titulos.size, nomes: nomes, pessoas: ate(quantas_recebem(titulos, caixa)))
  end

  # Sem quem recusou, está bloqueado ou não tem telefone. `caixa` é a do WhatsApp Oficial, que também alcança quem não tem
  # telefone e já falou por ela.
  def quantas_recebem(titulos, caixa)
    marcadas = @account.contacts.tagged_with(titulos, any: true).campaign_reachable
    pessoas = marcadas.where.not(phone_number: [nil, ''])
    pessoas = pessoas.or(marcadas.where(id: caixa.contact_inboxes.select(:contact_id))) if caixa
    pessoas.distinct.count(:id)
  end

  # O WhatsApp API aceita o público como texto JSON; o que não se lê é público vazio, como no envio.
  def em_lista(publico)
    Array.wrap(publico.is_a?(String) ? JSON.parse(publico) : publico)
  rescue JSON::ParserError
    []
  end

  # O público salvo e quantas pessoas ele tem no canal, contadas quando ele foi salvo.
  def pelo_publico(publico, canal)
    return if publico.nil?

    nome = publico.name.presence || publico.campaign_name
    total = publico.channels.to_h.dig(canal, 'count')
    total ? texto('publico', nome: nome, pessoas: ate(total)) : nome
  end

  def ate(total) = texto('ate_pessoas', count: total, total: numero(total))
  def faltam(total) = texto('faltam_pessoas', count: total, total: numero(total))
  def numero(total) = ActiveSupport::NumberHelper.number_to_delimited(total)

  # O texto como o cliente vai ler: o que muda de pessoa para pessoa aparece entre colchetes, e não como código.
  def legivel(mensagem, valores = {})
    preenchida = ::CampaignJourney::TemplatePlaceholders.render(mensagem, valores.to_h.transform_keys(&:to_s))
    campos = ::CampaignJourney::TemplatePlaceholders.keys(preenchida).index_with { |campo| entre_colchetes(campo) }.compact
    ::CampaignJourney::TemplatePlaceholders.render(preenchida, campos)
  end

  # "[primeiro nome do cliente]" ou, na coluna do público, "[Vencimento]"; nil quando não é campo conhecido.
  def entre_colchetes(campo)
    catalogo = ::TemplateFields::Catalog
    return "[#{catalogo.audience_column(campo)}]" if catalogo.audience_key?(campo)

    chave = CAMPOS_DO_CLIENTE.fetch(campo, campo)
    "[#{catalogo.label(chave)}]" if catalogo.known?(chave)
  end

  # As variáveis de quem sai para um público salvo: valem estas, e não as do modelo, como no envio.
  def do_publico(ligacoes, padroes)
    ligadas = ligacoes.to_h.to_h { |chave, ligacao| [chave.to_s, da_ligacao(ligacao.to_h.stringify_keys)] }
    padroes.to_h.transform_keys(&:to_s).merge(ligadas.compact)
  end

  def da_ligacao(ligacao)
    valor = ligacao['value'].to_s
    case ligacao['source']
    when 'fixed' then valor.squish.presence
    when 'column' then "[#{valor}]"
    when 'contact' then entre_colchetes("contact.#{valor}")
    when 'field' then entre_colchetes(valor)
    end
  end

  # No WhatsApp Oficial quem sai é o modelo aprovado, e não o texto do campo mensagem.
  def do_modelo(caixa, parametros, do_publico = {})
    parametros = parametros.to_h.with_indifferent_access
    modelos = Array(caixa&.channel.try(:message_templates))
    modelo = modelos.find { |um| um['name'] == parametros[:name] && um['language'].to_s.casecmp?(parametros[:language].to_s) }
    corpo = corpo_do_modelo(modelo)
    legivel(corpo, do_corpo(parametros[:processed_params]).merge(do_publico)) if corpo.present?
  end

  def corpo_do_modelo(modelo) = Array(modelo&.dig('components')).find { |parte| parte['type'] == 'BODY' }&.dig('text')

  # O formato novo separa o corpo (`body`); o antigo manda as variáveis soltas.
  def do_corpo(processados)
    processados = processados.to_h
    (processados['body'].is_a?(Hash) ? processados['body'] : processados).select { |_, valor| valor.is_a?(String) || valor.is_a?(Numeric) }
  end
end
