# As chaves que a tela mostra dentro de `custom_attributes` e `additional_attributes` (#4082).
#
# O gerador só sabe dizer "objeto com chaves livres", e a API aceita qualquer nome: "anota o CPF do Pedro" era gravado
# numa chave que nenhuma tela lê, o Guia dizia "salvei" e a ficha continuava vazia. Os campos de `custom_attributes`
# são de cada conta, então isto é lido na hora, e não gerado no build.
#
# - `texto`: o que vai para o modelo junto do formato da ação;
# - `arrumado`: a chave escrita de outro jeito vai para a que a tela lê, sem gastar outra ida ao modelo. Só quando o
#   nome é o mesmo (sem acento, maiúscula e espaço); o que não casa fica como veio.
class Autonomia::Guide::Formatos::ChavesDaFicha
  DA_CONTA = 'custom_attributes'.freeze
  DA_PLATAFORMA = 'additional_attributes'.freeze
  MODELOS = { 'Contact' => 'contact_attribute', 'Company' => 'company_attribute', 'Crm::Card' => 'card_attribute',
              'Conversation' => 'conversation_attribute' }.freeze
  CPF = 'cpf'.freeze
  CNPJ = 'cnpj'.freeze
  # Campos com linha própria na ficha, sem definição na conta: { onde => { chave => [nome, como gravar] } }.
  FIXAS = {
    'Contact' => {
      DA_CONTA => { CPF => ['CPF', 'só os 11 dígitos'] },
      DA_PLATAFORMA => {
        'city' => ['Cidade', nil], 'country' => ['Nome do país', nil], 'country_code' => ['Sigla do país', 'duas letras: BR'],
        'company_name' => ['Nome da empresa', nil], 'description' => ['Sobre a pessoa', nil],
        'social_profiles' => ['Redes sociais', 'objeto {"instagram": "usuario"}, sempre com todas: o que faltar sai']
      }
    },
    'Company' => { DA_PLATAFORMA => { CNPJ => ['CNPJ', 'só os 14 caracteres'], 'city' => ['Cidade', nil] } }
  }.freeze
  # Sem linha na ficha, mas a plataforma lê: o botão do retorno automático, no cartão do CRM.
  SEM_LINHA = { 'Contact' => [::Crm::Ai::Config::CONTACT_FOLLOWUP_DISABLED_KEY] }.freeze
  TIPOS = { 'number' => 'número', 'currency' => 'número', 'percent' => 'número', 'link' => 'link', 'date' => 'data AAAA-MM-DD',
            'checkbox' => 'true/false', 'pessoa' => 'id do usuário', 'contato' => 'id do contato' }.freeze
  MAX_CAMPOS = 40
  MAX_OPCOES = 12
  MAX_NOME = 60

  def initialize(acao, conta)
    @conta = conta
    formato = ::Autonomia::Guide::Formatos.para(acao) || {}
    @modelo = formato['modelo']
    @campos = formato['campos'] || {}
  end

  # Quais dos dois objetos esta ação grava com chave livre.
  def livres
    @livres ||= MODELOS.key?(@modelo) && @conta ? [DA_CONTA, DA_PLATAFORMA].select { |nome| @campos.dig(nome, 'tipo') == 'objeto_livre' } : []
  end

  def texto
    return if livres.empty?

    [*livres.flat_map { |onde| linhas(onde) }, sem_campo, conversa].compact.join("\n")
  end

  def arrumado(valores)
    enviados = valores.slice(*livres).select { |_onde, chaves| chaves.is_a?(Hash) }
    # O objeto que veio vazio continua no pedido; o que esvaziou porque tudo dele mudou de lugar sai.
    certos = enviados.select { |_onde, chaves| chaves.empty? }
    enviados.each do |onde, chaves|
      chaves.each do |chave, valor|
        destino, certa = lugar(onde, chave, [enviados, certos])
        certos[destino] = certos[destino].to_h.merge(certa => como_a_tela_grava(certa, valor))
      end
    end
    valores.except(*enviados.keys).merge(certos)
  end

  # A chave que nenhuma tela mostra. Em `custom_attributes`, a que não tem campo aparece na ficha com o próprio nome.
  def fora_da_tela?(onde, chave)
    return false unless onde == DA_PLATAFORMA && FIXAS.key?(@modelo)

    !fixas(onde).key?(chave) && Array(SEM_LINHA[@modelo]).exclude?(chave)
  end

  private

  def linhas(onde)
    campos = nomes(onde)
    return ["#{onde}: a conta não tem campo próprio aqui."] if campos.empty?

    sobra = campos.size - MAX_CAMPOS
    ["#{onde}, as chaves que a tela mostra:", *campos.first(MAX_CAMPOS).map { |chave, texto| "- #{chave}: #{texto}" },
     ("(e mais #{sobra}: leia custom_attribute_definitions)" if sobra.positive?)].compact
  end

  def nomes(onde)
    fixos = fixas(onde).transform_values { |nome, como| [nome, como].compact.join(', ') }
    return fixos unless onde == DA_CONTA

    na_tela.to_h { |campo| [campo.attribute_key, descricao(campo)] }.merge(fixos)
  end

  def descricao(campo)
    opcoes = Array(campo.attribute_values).first(MAX_OPCOES).join(', ')
    como = campo.list? ? "um de: #{opcoes}" : TIPOS[campo.attribute_display_type]
    [campo.attribute_display_name.to_s.truncate(MAX_NOME), como].compact.join(', ')
  end

  def sem_campo
    return unless livres.include?(DA_CONTA)

    'Informação sem chave aqui, que vale para vários registros: crie antes o campo em POST custom_attribute_definitions ' \
      "(attribute_model \"#{MODELOS[@modelo]}\") e grave na attribute_key dele.#{nota}"
  end

  def nota
    ' Se é só desta pessoa, anote em POST contacts/:contact_id/notes.' if @modelo == 'Contact'
  end

  def conversa
    'Mande merge: true; sem ele, os campos que você não mandar são apagados.' if @campos.key?('merge')
  end

  # [objeto, chave] onde a tela lê o que veio em `chave`. `ocupados`: o que veio no pedido e o que já foi posto no
  # lugar certo; a chave que já tem valor ali fica com ele, e a outra vai como veio.
  def lugar(onde, chave, ocupados)
    return [onde, chave] if conhecida?(onde, chave)

    achado = [onde, *(livres - [onde])].lazy.filter_map { |objeto| de_mesmo_nome(objeto, chave) }.first
    achado && ocupados.none? { |dados| dados[achado.first].to_h.key?(achado.last) } ? achado : [onde, chave]
  end

  def conhecida?(onde, chave)
    fixas(onde).key?(chave) || (onde == DA_CONTA && definicoes.any? { |campo| campo.attribute_key == chave })
  end

  def de_mesmo_nome(onde, chave)
    procurada = igualado(chave)
    por_chave, por_nome = pares(onde).map { |lado| lado.index_by { |certa, nome| igualado(nome || certa) } }
    certa = (por_chave[procurada] || por_nome[procurada])&.first if procurada.present?
    [onde, certa] if certa
  end

  # As chaves que a tela lê ali, procuradas pela própria chave e pelo nome que a pessoa vê. As fixas por último: com o
  # mesmo nome de um campo da conta ("c.p.f"), vale a linha própria da ficha.
  def pares(onde)
    daqui = onde == DA_CONTA ? na_tela.map { |campo| [campo.attribute_key, campo.attribute_display_name] } : []
    daqui += fixas(onde).map { |certa, (nome, _como)| [certa, nome] }
    [daqui.map { |certa, _nome| [certa] }, daqui]
  end

  def igualado(texto) = ::ContactImports::AttributeColumns.normalize(texto)

  # O CPF e o CNPJ ficam sem pontuação, como a ficha os grava e a busca os compara.
  def como_a_tela_grava(chave, valor)
    return valor unless [CPF, CNPJ].include?(chave) && valor.is_a?(String)

    numero = ::Relacionamentos::NumeroDeDocumento.new(valor)
    numero.tipo ? numero.canonico : valor
  end

  def fixas(onde) = FIXAS.dig(@modelo, onde) || {}

  def na_tela = definicoes.reject(&:oculto_na_tela)

  def definicoes
    @definicoes ||= @conta.custom_attribute_definitions.visiveis.where(attribute_model: MODELOS[@modelo]).order(:id).to_a
  end
end
