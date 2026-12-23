# O que todo leitor de campanha do cartão responde. Cada um diz de onde tira; aqui fica como se escreve para a pessoa.
class Autonomia::Guide::CartaoDaCampanha::Leitura
  CAMPOS_DO_CLIENTE = { 'contact.name' => 'nome', 'contact.first_name' => 'primeiro_nome', 'contact.company' => 'empresa' }.freeze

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

  # As etiquetas do público desta conta e quantas pessoas podem receber (sem quem recusou ou está bloqueado). O número é o
  # de agora: o público é lido no envio.
  def pelas_etiquetas(publico)
    ids = Array(publico).filter_map { |item| item.to_h.with_indifferent_access.values_at(:type, :id) }
                        .filter_map { |tipo, id| id if tipo == 'Label' }
    titulos = @account.labels.where(id: ids).order(:title).pluck(:title)
    return texto('sem_etiqueta') if titulos.empty?

    pessoas = @account.contacts.tagged_with(titulos, any: true).campaign_reachable.distinct.count(:id)
    texto('etiquetas', count: titulos.size, nomes: titulos.join(', '), pessoas: ate(pessoas))
  end

  # O público salvo e quantas pessoas ele tem no canal, contadas quando ele foi salvo.
  def pelo_publico(publico, canal)
    return if publico.nil?

    nome = publico.name.presence || publico.campaign_name
    total = publico.channels.to_h.dig(canal, 'count')
    total ? texto('publico', nome: nome, pessoas: ate(total)) : nome
  end

  def ate(total) = texto('ate_pessoas', count: total)

  # O texto como o cliente vai ler: o que muda de pessoa para pessoa aparece entre colchetes, e não como código.
  def legivel(mensagem, valores = {})
    preenchida = ::CampaignJourney::TemplatePlaceholders.render(mensagem, valores.to_h.transform_keys(&:to_s))
    ::CampaignJourney::TemplatePlaceholders.render(preenchida, CAMPOS_DO_CLIENTE.transform_values { |campo| "[#{texto("do_cliente.#{campo}")}]" })
  end

  # No WhatsApp Oficial quem sai é o modelo aprovado, e não o texto do campo mensagem.
  def do_modelo(caixa, parametros)
    parametros = parametros.to_h.with_indifferent_access
    modelos = Array(caixa&.channel.try(:message_templates))
    modelo = modelos.find { |um| um['name'] == parametros[:name] && um['language'].to_s.casecmp?(parametros[:language].to_s) }
    corpo = corpo_do_modelo(modelo)
    legivel(corpo, do_corpo(parametros[:processed_params])) if corpo.present?
  end

  def corpo_do_modelo(modelo) = Array(modelo&.dig('components')).find { |parte| parte['type'] == 'BODY' }&.dig('text')

  # O formato novo separa o corpo (`body`); o antigo manda as variáveis soltas.
  def do_corpo(processados)
    processados = processados.to_h
    (processados['body'].is_a?(Hash) ? processados['body'] : processados).select { |_, valor| valor.is_a?(String) || valor.is_a?(Numeric) }
  end
end
