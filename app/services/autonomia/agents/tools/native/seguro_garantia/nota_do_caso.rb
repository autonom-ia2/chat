# O TEXTO DA NOTA DO CASO PRONTO (#3991, PR 3): o que a equipe lê, na nota privada da conversa, para cotar ou ajustar sem recomeçar.
# Os dados vêm de `CasoParaAEquipe`; aqui só a forma, no idioma de quem chama (a `NotaNaHora` põe o da conta). O CPF de quem moveu a
# ação fica no documento, não na nota.
#
# Cada dado sai uma vez (#3998): o mesmo valor, número ou parte, vindo do cliente e de um ou mais documentos, vira uma linha com
# todas as origens. Quando as fontes divergem, a nota mostra cada versão e de onde ela veio, para a equipe conferir.
class Autonomia::Agents::Tools::Native::SeguroGarantia::NotaDoCaso
  Caso = Autonomia::Agents::Tools::Native::SeguroGarantia::CasoParaAEquipe
  TEXTOS = 'autonomia.contratados.akad.caso'.freeze
  CPF = 11
  PRAZOS = %w[inicio fim garantia_ate entregar_ate].freeze

  def initialize(caso)
    @caso = caso
    @dados = caso.dados
  end

  def texto
    [t('titulo', caso: t("casos.#{@caso.caso}")), *resumo, *documentos, *faltas].join("\n")
  end

  private

  def t(chave, **)
    I18n.t("#{TEXTOS}.#{chave}", **)
  end

  def resumo
    [quem_fala, parte('empresa'), parte('quem_pede'), lista('numeros', numeros), lista('valores', valores), lista('prazos', prazos),
     lista('coberturas', coberturas), o_que_contou].compact
  end

  def lista(chave, itens)
    t(chave, lista: itens.join(' · ')) if itens.any?
  end

  def quem_fala
    t('quem_fala', quem: t("quem_fala_e.#{@dados['quem_fala']}")) if Caso::QUEM_FALA.include?(@dados['quem_fala'])
  end

  def o_que_contou
    t('o_que_contou', texto: @dados['o_que_o_cliente_contou'].to_s.squish) if @dados['o_que_o_cliente_contou'].present?
  end

  # A versão que vale na linha da parte: a que o cliente disse, senão a do primeiro documento (a correção dele não cai para baixo).
  # Depois, com a origem de cada uma, a outra com CNPJ ("fontes divergem") e o nome sem CNPJ ("também citado como"): sem o CNPJ,
  # nada diz se é a mesma parte escrita de outro jeito.
  def parte(chave)
    versoes = @caso.versoes(chave.to_sym)
    principal = versoes.first
    return if principal.nil?

    com_cnpj, sem_cnpj = (versoes - [principal]).partition { |versao| versao[:documento] }
    origem = versoes.size > 1 ? " (#{origens(principal[:origens])})" : ''
    [t(chave, nome: principal[:nome] || t('sem_nome'), documento: documento(principal[:documento]), origem: origem),
     outras('divergem', com_cnpj), outras('citado_como', sem_cnpj)].compact.join(' ')
  end

  def outras(chave, versoes)
    t(chave, lista: versoes.map { |versao| versao_da_parte(versao) }.join(' · ')) if versoes.any?
  end

  # O nome sem CNPJ vai só com o nome.
  def versao_da_parte(versao)
    nome = versao[:documento] ? "#{versao[:nome] || t('sem_nome')}, #{documento(versao[:documento])}" : versao[:nome]
    "#{nome} (#{origens(versao[:origens])})"
  end

  # :cliente, :antes ou o nome do arquivo.
  def origens(lista)
    lista.map { |origem| origem.is_a?(Symbol) ? t("origem.#{origem}") : t('origem.arquivo', arquivo: origem) }.join(', ')
  end

  def documento(numero)
    return t('sem_documento') if numero.blank?

    numero.to_s.delete('^0-9').size == CPF ? t('cpf_no_documento') : numero
  end

  def numeros
    @caso.numeros.map { |de, numero| "#{t("numero_de.#{Caso::NUMEROS.include?(de) ? de : 'outro'}")} #{numero}" }
  end

  # O valor que o cliente disse e é o de uma garantia lida vai na linha dela; diferente, sai na própria linha. O mesmo valor em dois
  # documentos sai uma vez, com os dois.
  def valores
    garantias = garantias_agrupadas
    [valor_do_cliente(garantias), *valores_dos_documentos, *garantias.map { |garantia| linha_da_garantia(garantia) },
     *ditos_antes('valor').map { |valor| t('valor_dito_antes', valor: dinheiro(valor)) }].compact
  end

  # nil quando não disse, ou quando o valor é o de uma garantia lida: aí a origem entra na linha dela.
  def valor_do_cliente(garantias)
    dito = decimal(@dados['valor'])
    return if dito.nil?

    igual = garantias.find { |garantia| decimal(garantia[:valor]) == dito }
    if igual
      igual[:fontes] << t('origem.cliente')
      return
    end

    t('valor_do_cliente', valor: dinheiro(@dados['valor']), base: @dados['base_do_valor'].presence || t('sem_base'))
  end

  def valores_dos_documentos
    com_valor = @caso.lidos.select { |_, lido| lido['valor_do_documento'] }
    com_valor.group_by { |_, lido| decimal(lido['valor_do_documento']) || lido['valor_do_documento'] }.values.map do |iguais|
      t('valor_do_documento', valor: dinheiro(iguais.first.last['valor_do_documento']), arquivo: iguais.map { |anexo, _| nome(anexo) }.join(', '))
    end
  end

  # { para:, valor:, base:, fontes: }, uma por garantia diferente.
  def garantias_agrupadas
    @caso.garantias_por_anexo.each_with_object({}) do |(anexo, garantia), grupos|
      valor = garantia['valor_da_garantia'] || garantia['valor']
      base = base_da_garantia(garantia)
      next if valor.nil? && base.nil?

      grupo = grupos[[garantia['para'], decimal(valor) || valor, base]] ||= { para: garantia['para'], valor: valor, base: base, fontes: [] }
      grupo[:fontes] |= [fonte(anexo, garantia['pagina'])]
    end.values
  end

  def base_da_garantia(garantia)
    t('percentual', percentual: garantia['percentual'], sobre: garantia['percentual_sobre'].to_s.tr('_', ' ')) if garantia['percentual']
  end

  def linha_da_garantia(garantia)
    t('valor_da_garantia', para: t("para.#{garantia[:para]}", default: garantia[:para].to_s), valor: (dinheiro(garantia[:valor]) if garantia[:valor]),
                           base: garantia[:base], fontes: garantia[:fontes].join('; ')).squish
  end

  def fonte(anexo, pagina)
    pagina.present? ? t('fonte_com_pagina', arquivo: nome(anexo), pagina: pagina) : nome(anexo)
  end

  # A data que vale; se o cliente disse uma e o documento traz outra, a do documento vai junto, com o arquivo.
  def prazos
    PRAZOS.filter_map do |campo|
      data = @caso.public_send(campo)
      "#{t("prazo.#{campo}")} #{dia(data)}#{prazo_divergente(campo)}" if data.present?
    end
  end

  def prazo_divergente(campo)
    dito = @dados[campo].presence
    lido, anexo = @caso.prazo_lido(campo)
    return if dito.nil? || lido.blank? || dia(dito) == dia(lido)

    t('prazo_diverge', data: dia(lido), arquivo: nome(anexo))
  end

  def coberturas
    dos_documentos = @caso.leituras.flat_map do |lido|
      [(t('cobertura.trabalhista') if lido['cobertura_trabalhista']), (t('cobertura.multas') if lido['cobertura_de_multas']),
       *lido['atencao'].to_a.map { |atencao| t("atencao.#{atencao['o_que']}", default: atencao['o_que'].to_s) }]
    end
    (Array(@dados['coberturas_exigidas']) + dos_documentos).compact_blank.uniq { |cobertura| cobertura.to_s.squish.downcase }
  end

  def ditos_antes(campo)
    Array(@dados[Caso::CasoGuardado::DITOS_ANTES].to_h[campo])
  end

  def documentos
    linhas = @caso.anexos.map { |anexo| do_anexo(anexo) } + @caso.vistos.map { |visto| do_visto(visto) }
    linhas.any? ? [t('documentos'), *linhas] : [t('sem_documentos')]
  end

  def do_anexo(anexo)
    lido = @caso.lidos.find { |com_leitura, _| com_leitura.id == anexo.id }&.last
    return "- #{nome(anexo)}: #{t("tipo.#{lido['tipo']}", default: lido['tipo'].to_s)}" if lido
    return "- #{nome(anexo)}: #{t('nao_lido')}" if Caso::Edital::AnexosDoCliente.legivel?(anexo)

    "- #{nome(anexo)}: #{t('nao_abre')}"
  end

  def do_visto(visto)
    "- #{t("tipo.#{visto['tipo']}")}: #{visto['descricao'].to_s.squish.presence || t('sem_descricao')} #{t('visto')}"
  end

  def faltas
    return [t('nada_falta')] if @caso.faltas.empty?

    com_quem = ->(falta) { t(@caso.nao_tem.include?(falta) ? 'com_o_cliente_sem' : 'com_o_cliente') }
    [t('falta'), *@caso.faltas.map { |falta| "- #{t("faltas.#{falta}")}: #{com_quem.call(falta)}" }]
  end

  def nome(anexo)
    Caso::Edital::AnexosDoCliente.nome(anexo)
  end

  def decimal(valor)
    BigDecimal(valor.to_s, exception: false) if valor.present?
  end

  def dinheiro(valor)
    numero = BigDecimal(valor.to_s, exception: false)
    return valor.to_s if numero.nil?

    ActiveSupport::NumberHelper.number_to_currency(numero, unit: 'R$', format: '%u %n', separator: ',', delimiter: '.')
  end

  def dia(iso)
    Date.iso8601(iso.to_s.first(10)).strftime('%d/%m/%Y')
  rescue Date::Error
    iso.to_s
  end
end
