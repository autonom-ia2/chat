# COTAR SEGURO GARANTIA (#3967): confere o pedido, a empresa e o valor, cota na Akad e deixa a minuta para sair antes da resposta
# (`SeguroGarantia::EntregaDaMinuta`). O mesmo pedido na mesma conversa não cota de novo.
#
# ORDEM, do que não custa nada para o que custa: o que falta, o teto, o turno superado, a cotação repetida, a empresa, o valor
# liberado e, por fim, quem pede e a cotação.
class Autonomia::Agents::Tools::Native::CotarSeguroGarantia < Autonomia::Agents::Tools::Native::Base
  include Autonomia::Agents::Tools::Native::SeguroGarantia::Ferramenta

  SeguroGarantia = Autonomia::Agents::Tools::Native::SeguroGarantia
  Minuta = SeguroGarantia::EntregaDaMinuta
  QuemPede = SeguroGarantia::QuemPede
  Falhas = SeguroGarantia::FalhasDaGarantia

  TEXTO_DOS_DADOS = 'Para cotar ainda falta, ou veio fora do formato: %<campos>s. Peça ao cliente só isso, sem repetir o que ele já ' \
                    'disse, e chame de novo com tudo o que já tem. Ele já disse que não sabe: use a suposição da sua instrução (4.4) e ' \
                    'ponha o campo em supostos. O resto que ele não disse vai como null, nunca inventado.'.freeze
  TEXTO_DO_PROCESSO = ' O número do processo tem 20 dígitos (0000000-00.0000.0.00.0000): mande só ele, inteiro, sem a vara nem outro texto. ' \
                      'Se você já tem o número inteiro, não pergunte ao cliente: chame de novo com ele.'.freeze
  TEXTO_DO_ADMINISTRATIVO = ' O número é o do processo administrativo do débito, sem outro texto; ele costuma estar na CDA ou no auto de ' \
                            'infração.'.freeze
  TEXTO_SEM_NUMERO = ' O número nunca é suposto. O cliente não tem: não pergunte de novo, chame montar_caso_garantia com caso %<caso>s e o ' \
                     'que você já sabe, e ela leva o caso à equipe.'.freeze
  TEXTO_DO_ACRESCIMO = 'O acréscimo passa de 30%%, e esta seguradora não faz. Nada foi cotado. Não peça o percentual de novo: diga ao cliente ' \
                       'em uma frase que a equipe cota esse caso com ele, e chame montar_caso_garantia com caso %<caso>s e o que você já ' \
                       'sabe, com o percentual em o_que_o_cliente_contou. Ela leva o caso à equipe e diz se falta algo.'.freeze
  # O caso de `montar_caso_garantia` de cada garantia de processo.
  CASOS = { 'recursal' => 'outra', 'civel' => 'judicial_civel', 'trabalhista' => 'execucao_trabalhista', 'execucao_fiscal' => 'judicial_fiscal',
            'fiscal_antecipatoria' => 'judicial_fiscal' }.freeze
  TEXTO_DO_TETO = 'A garantia passa de 30% do valor do documento, e esta seguradora não cobre mais que isso. Diga ao cliente em uma ' \
                  'frase que esse valor precisa da equipe e passe a conversa. A nota para a equipe já foi deixada.'.freeze
  TEXTO_DO_VALOR = 'Para esse valor a equipe precisa pedir um aumento à seguradora. Diga isso ao cliente em uma frase, sem falar de ' \
                   'limite, e passe a conversa. A nota para a equipe já foi deixada.'.freeze
  TEXTO_DA_MULTA = 'O contrato é entre empresas e pede cobertura de multas, que nesta seguradora precisa ser incluída pela equipe. Nada foi ' \
                   'cotado. Diga ao cliente em uma frase que a equipe inclui essa cobertura e cota com ele, e passe a conversa. A nota para ' \
                   'a equipe já foi deixada.'.freeze
  TEXTO_DO_COMECADO = 'O contrato começou em %<inicio>s, há mais de dois meses. Nada foi cotado: a garantia de contrato já em ' \
                      'andamento passa pela equipe, que confere com a seguradora. Se essa data é só a do papel e o contrato ainda não ' \
                      'começou, pergunte ao cliente o dia em que ele começa e cote de novo com ele. Se já começou, diga em uma frase ' \
                      'que a equipe confere esse caso com a seguradora, sem prometer que sai, e chame montar_caso_garantia com caso ' \
                      'contrato_em_andamento, inicio %<inicio_iso>s e o que você já sabe: ele leva o caso à equipe e diz se falta ' \
                      'algo.'.freeze
  TEXTO_DO_DEPOSITO = 'O depósito deste recurso vai até %<maximo>s. Peça ao cliente para conferir o valor e qual é o recurso, e ' \
                      'chame de novo.'.freeze
  TEXTO_DA_EMPRESA = 'situacao: %<situacao>s. Nada foi cotado. Diga ao cliente em uma frase que quem finaliza essa parte é a equipe, ' \
                     'sem dizer o motivo, e passe a conversa. A nota para a equipe já foi deixada.'.freeze
  TEXTO_DEMAIS = Autonomia::Agents::Tools::Native::ConferirEmpresaGarantia::TEXTO_DEMAIS
  TEXTO_EM_ANALISE = 'A seguradora pôs uma análise nesta cotação, e o preço não é firme. Não diga o preço. Diga ao cliente em uma ' \
                     'frase que a equipe confirma o preço com ele e passe a conversa. A nota para a equipe já foi deixada.'.freeze
  TEXTO_EM_ANDAMENTO = 'Esta mesma cotação já está sendo feita. Não chame de novo neste turno: o preço vem na primeira chamada.'.freeze

  class << self
    include Autonomia::Agents::Tools::Native::PortaDoContratado

    # ESCREVE: abre a cotação na seguradora e manda a minuta ao cliente.
    def escreve? = true

    def slug
      'cotar_seguro_garantia'
    end

    def tool_name
      'Cotar seguro garantia'
    end

    def description
      'Cota o seguro garantia e devolve o preço à vista, as parcelas e até quando vale. A minuta em PDF, o rascunho da apólice, sai ' \
        'antes da sua resposta quando pdf_vai_junto é true. Chame assim que tiver os dados: a ferramenta diz o que ainda falta ' \
        '(`faltando`). O que o cliente não disse vai como null, menos o que a 4.4 da instrução manda supor, que vai com o nome em ' \
        'supostos. Nunca invente preço, valor, CNPJ nem número.'
    end

    def args_registraveis
      %w[modalidade tipo_de_contrato cobertura_trabalhista recurso anos acao acrescimo]
    end

    def params
      SeguroGarantia::ParametrosDaGarantia::LISTA
    end
  end

  def call
    return error('garantia_sem_conversa') if conversa.nil?

    recusa_do_pedido || recusa_do_turno || responder(cotacao.repetida) || recusa_das_partes || cotar_agora
  rescue Autonomia::Seguradoras::Akad::Erro => e
    falhou(e)
  end

  private

  def recusa_do_pedido
    return acrescimo_com_a_equipe if pedido_da_garantia.acrescimo_acima_do_teto?

    faltando = pedido_da_garantia.faltando
    return recusar('dados_da_garantia', texto_dos_dados(faltando), faltando: faltando) if faltando.any?

    com_a_equipe(TEXTO_DO_TETO) if pedido_da_garantia.acima_do_teto?
  end

  # Sem nota daqui: quem deixa é `montar_caso_garantia`, com o caso inteiro.
  def acrescimo_com_a_equipe
    recusar('acrescimo_com_a_equipe', format(TEXTO_DO_ACRESCIMO, caso: CASOS.fetch(pedido_da_garantia.modalidade)))
  end

  def texto_dos_dados(faltando)
    texto = format(TEXTO_DOS_DADOS, campos: faltando.join(', '))
    caso = CASOS[pedido_da_garantia.modalidade]
    return texto unless caso && faltando.include?('numero_do_documento')

    do_numero = pedido_da_garantia.modalidade == 'fiscal_antecipatoria' ? TEXTO_DO_ADMINISTRATIVO : TEXTO_DO_PROCESSO
    "#{texto}#{do_numero}#{format(TEXTO_SEM_NUMERO, caso: caso)}"
  end

  # A garantia de um contrato que já começou há meses (#3991).
  def contrato_ja_comecou?
    SeguroGarantia::PedidoDeGarantia::DE_CONTRATO.include?(pedido_da_garantia.modalidade) &&
      garantia['inicio'] < Date.current - SeguroGarantia::PedidoDeGarantia::DIAS_DE_CONTRATO_COMECADO
  end

  # Sem nota daqui: a data pode ser só a do papel. Com o contrato começado de verdade, o agente monta o caso (`montar_caso_garantia`,
  # caso contrato_em_andamento, #3998), e a nota sai de lá.
  def ja_comecou
    recusar('contrato_ja_comecou', format(TEXTO_DO_COMECADO, inicio: garantia['inicio'].strftime('%d/%m/%Y'), inicio_iso: garantia['inicio'].iso8601))
  end

  # O CNPJ trocado vem antes da empresa: ela seria cadastrada na seguradora.
  def recusa_das_partes
    recusa_da_troca(garantia['cnpj_da_empresa']) || recusa_da_empresa
  end

  # O contrato começado vem depois do turno: o cliente pode já ter corrigido a data.
  def recusa_do_turno
    return recusar('turno_superado', TURNO_SUPERADO) if turno_superado?

    ja_comecou if contrato_ja_comecou?
  end

  def recusa_da_empresa
    return recusar('empresas_demais', TEXTO_DEMAIS) if SeguroGarantia::EmpresaDaGarantia.demais?(conversa, garantia['cnpj_da_empresa'])

    unless da_empresa.situacao == :pode_cotar
      nota_da_empresa(da_empresa)
      return recusar('empresa_com_a_equipe', format(TEXTO_DA_EMPRESA, situacao: da_empresa.situacao))
    end
    recusa_do_deposito || (com_a_equipe(TEXTO_DO_VALOR) unless da_empresa.cabe?(pedido_da_garantia.valor_segurado))
  end

  # O teto do depósito de cada recurso é público e muda todo ano: vem da Akad.
  def recusa_do_deposito
    return unless pedido_da_garantia.modalidade == 'recursal'

    numero = Autonomia::Seguradoras::Akad::PedidoDeCotacao::RECURSOS.fetch(garantia['recurso']).to_i
    maximo = da_empresa.dados['recursos'].to_a.find { |recurso| recurso['id'] == numero }&.fetch('deposito')
    return if maximo.nil? || garantia['valor_da_garantia'] <= maximo

    texto = format(TEXTO_DO_DEPOSITO, maximo: SeguroGarantia::ResumoDaGarantia::Dinheiro.brl(maximo))
    recusar('deposito_acima_do_teto', texto, faltando: %w[valor_da_garantia])
  end

  def com_a_equipe(texto)
    nota_do_valor('valor_com_a_equipe')
    recusar('valor_com_a_equipe', texto)
  end

  def nota_do_valor(falha, assunto: garantia['cnpj_da_empresa'])
    cnpj = garantia['cnpj_da_empresa']
    nota(falha, assunto, valor: SeguroGarantia::ResumoDaGarantia::Dinheiro.brl(garantia['valor_da_garantia']), cnpj: cnpj)
  end

  def cotar_agora
    responder(cotacao.nova(da_empresa)) || ja_cotando
  rescue QuemPede::NaoEncontrado
    campo = pedido_da_garantia.pessoa? ? 'cep_de_quem_pede' : 'documento_de_quem_pede'
    recusar('quem_pede_nao_encontrado', Falhas::TEXTO_NAO_ENCONTRADO, faltando: [campo])
  rescue QuemPede::Indisponivel
    recusar('consulta_de_cnpj_indisponivel', Falhas::TEXTO_INDISPONIVEL)
  rescue SeguroGarantia::CotacaoDaGarantia::MultaEntreEmpresas
    multa_com_a_equipe
  end

  def multa_com_a_equipe
    nota_do_valor('multa_com_a_equipe', assunto: garantia.values_at('cnpj_da_empresa', 'numero_do_documento').join(':'))
    recusar('multa_com_a_equipe', TEXTO_DA_MULTA)
  end

  def ja_cotando
    recusar('garantia_em_andamento', TEXTO_EM_ANDAMENTO)
  end

  # -> nil sem cotação (o pedido ainda não foi cotado).
  def responder(feita)
    return if feita.nil?

    if feita.cotacao['pendente']
      nota('cotacao_em_analise', feita.id, numero: feita.cotacao['numero'])
      return recusar('garantia_em_analise', TEXTO_EM_ANALISE)
    end
    nota('civel_sem_a_vara', feita.id, numero: feita.cotacao['numero'], vara: garantia['tribunal']) if feita.cotacao.dig('garantia', 'sem_a_vara')
    tem_minuta = Minuta.garantir(cliente, feita)
    JSON.generate(SeguroGarantia::ResumoDaGarantia.da_cotacao(feita, fuso).merge(entrega(feita, tem_minuta), avisos(feita)).compact)
  end

  def entrega(feita, tem_minuta)
    return { pdf_vai_junto: false, ja_enviado: true } if Minuta.mensagem(feita)
    return { pdf_vai_junto: false } unless tem_minuta

    delivery.trocar_cartao(Minuta.cartao(feita))
    { pdf_vai_junto: true }
  end

  # A emissão que vai precisar da equipe é dita já aqui, para o agente não pedir o "sim" à toa. Na licitação, quem ganha precisa de outra
  # garantia, maior, para assinar o contrato: o aviso vai em toda cotação dela, não só quando o agente lembra (#3991).
  def avisos(feita)
    garantia = feita.cotacao['garantia']
    { emissao: ('precisa_da_equipe' if garantia.values_at(*SeguroGarantia::ResumoDaGarantia::COM_A_EQUIPE).any? ||
                                       SeguroGarantia::UmaPorProcesso.com_a_equipe?(feita)),
      prazo_minimo_de_90_dias: (true if garantia['estendida']),
      se_ganhar_pede_outra_garantia: (true if garantia['modalidade'] == 'licitante') }
  end

  # Nunca `pedido`: esse é o público do `Native::Base`.
  def pedido_da_garantia
    @pedido_da_garantia ||= SeguroGarantia::PedidoDeGarantia.new(params)
  end

  def garantia
    pedido_da_garantia.garantia
  end

  def da_empresa
    empresa(garantia['cnpj_da_empresa'])
  end

  def cotacao
    @cotacao ||= SeguroGarantia::CotacaoDaGarantia.new(cliente: cliente, agent: agent, conversa: conversa, pedido: pedido_da_garantia)
  end
end
