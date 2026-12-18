# O TEXTO DA NOTA DO CASO PRONTO (#3991, PR 3): o que a equipe lê, na nota privada da conversa, para cotar ou ajustar sem recomeçar.
# Os dados vêm de `CasoParaAEquipe`; aqui só a forma, no idioma de quem chama (a `NotaNaHora` põe o da conta). O CPF de quem moveu a
# ação fica no documento, não na nota.
class Autonomia::Agents::Tools::Native::SeguroGarantia::NotaDoCaso
  Caso = Autonomia::Agents::Tools::Native::SeguroGarantia::CasoParaAEquipe
  TEXTOS = 'autonomia.contratados.akad.caso'.freeze
  CPF = 11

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
    [quem_fala, parte('empresa', @caso.empresa), parte('quem_pede', @caso.quem_pede), lista('numeros', numeros),
     lista('valores', valores), lista('prazos', prazos), lista('coberturas', coberturas), o_que_contou].compact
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

  def parte(chave, parte)
    return if parte[:nome].blank? && parte[:documento].blank?

    linha = t(chave, nome: parte[:nome].presence || t('sem_nome'), documento: documento(parte[:documento]))
    parte[:outro] ? "#{linha} #{t('nao_bate', documento: documento(parte[:outro]))}" : linha
  end

  def documento(numero)
    return t('sem_documento') if numero.blank?

    numero.to_s.delete('^0-9').size == CPF ? t('cpf_no_documento') : numero
  end

  def numeros
    @caso.numeros.map { |de, numero| "#{t("numero_de.#{Caso::NUMEROS.include?(de) ? de : 'outro'}")} #{numero}" }
  end

  def valores
    do_cliente = (do_cliente_valor if @dados['valor'].present?)
    dos_documentos = @caso.lidos.filter_map do |anexo, lido|
      t('valor_do_documento', valor: dinheiro(lido['valor_do_documento']), arquivo: nome(anexo)) if lido['valor_do_documento']
    end
    [do_cliente, *dos_documentos, *@caso.garantias_por_anexo.filter_map { |anexo, garantia| da_garantia(anexo, garantia) }].compact
  end

  def do_cliente_valor
    t('valor_do_cliente', valor: dinheiro(@dados['valor']), base: @dados['base_do_valor'].presence || t('sem_base'))
  end

  def da_garantia(anexo, garantia)
    valor = garantia['valor_da_garantia'] || garantia['valor']
    base = (t('percentual', percentual: garantia['percentual'], sobre: garantia['percentual_sobre'].to_s.tr('_', ' ')) if garantia['percentual'])
    return if valor.nil? && base.nil?

    t('valor_da_garantia', para: t("para.#{garantia['para']}", default: garantia['para'].to_s), valor: (dinheiro(valor) if valor),
                           base: base, arquivo: nome(anexo), pagina: garantia['pagina']).squish
  end

  def prazos
    { 'inicio' => @caso.inicio, 'fim' => @caso.fim, 'garantia_ate' => @caso.garantia_ate, 'entregar_ate' => @caso.entregar_ate }
      .compact_blank.map { |chave, data| "#{t("prazo.#{chave}")} #{dia(data)}" }
  end

  def coberturas
    dos_documentos = @caso.leituras.flat_map do |lido|
      [(t('cobertura.trabalhista') if lido['cobertura_trabalhista']), (t('cobertura.multas') if lido['cobertura_de_multas']),
       *lido['atencao'].to_a.map { |atencao| t("atencao.#{atencao['o_que']}", default: atencao['o_que'].to_s) }]
    end
    (Array(@dados['coberturas_exigidas']) + dos_documentos).compact_blank.uniq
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
