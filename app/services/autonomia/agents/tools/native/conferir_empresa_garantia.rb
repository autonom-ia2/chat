# CONFERIR EMPRESA (#3967): dá para cotar a garantia para este CNPJ agora, e o valor cabe? Serve antes de existir edital: o cliente
# quer só saber se a empresa tem como contratar. O limite e o motivo da recusa nunca vão ao modelo; o motivo vai à equipe.
class Autonomia::Agents::Tools::Native::ConferirEmpresaGarantia < Autonomia::Agents::Tools::Native::Base
  include Autonomia::Agents::Tools::Native::SeguroGarantia::Ferramenta

  SeguroGarantia = Autonomia::Agents::Tools::Native::SeguroGarantia
  TEXTO_DO_CNPJ = 'O CNPJ não confere ou não veio. Peça ao cliente para conferir só esse número.'.freeze
  TEXTO_DO_CPF = 'Esse número é um CPF: o seguro garantia aqui é só para empresa. Nada foi feito. Diga isso ao cliente em uma frase e ' \
                 'pergunte se a garantia é para uma empresa dele, com o CNPJ dela. Não tem empresa: passe a conversa para a equipe, que ' \
                 'fala com ele sobre outra saída.'.freeze
  TEXTO_DEMAIS = 'Esta conversa já conferiu três empresas. Diga ao cliente que a equipe continua com as outras e passe a conversa.'.freeze

  class << self
    include Autonomia::Agents::Tools::Native::PortaDoContratado

    # ESCREVE: a empresa que ainda não está na seguradora é cadastrada para a análise.
    def escreve? = true

    def slug
      'conferir_empresa_garantia'
    end

    def tool_name
      'Conferir empresa para a garantia'
    end

    def description
      'Diz se dá para cotar o seguro garantia para uma empresa agora (situacao: pode_cotar, em_analise ou precisa_da_equipe) e, ' \
        'com um valor, se ele cabe (valor_cabe). Chame assim que tiver o CNPJ da empresa que contrata. Nunca diga ao cliente ' \
        'limite, recusa ou motivo.'
    end

    def args_registraveis
      %w[valor_da_garantia]
    end

    def params
      [{ 'name' => 'cnpj_da_empresa', 'type' => 'string', 'required' => true,
         'description' => 'CNPJ da empresa que contrata a garantia, como o cliente mandou, mesmo com 11 dígitos: quem diz se é CPF ' \
                          'de pessoa é esta ferramenta.' },
       { 'name' => 'valor_da_garantia', 'type' => 'number', 'required' => false,
         'description' => 'Quanto a garantia precisa cobrir, em reais, se o cliente já disse. Só com o valor da licitação ou do ' \
                          'contrato, mande null e pergunte quanto a garantia precisa cobrir. No recurso e nos processos, já com o ' \
                          'acréscimo (com 30%, o valor vezes 1,3).' }]
    end
  end

  def call
    return error('garantia_sem_conversa') if conversa.nil?

    cnpj = SeguroGarantia::PedidoDeGarantia.documento_da_empresa(params['cnpj_da_empresa'])
    return recusa_do_numero if cnpj.nil?
    return recusar('turno_superado', TURNO_SUPERADO) if turno_superado?

    recusa_da_troca(cnpj) || conferir(cnpj)
  rescue Autonomia::Seguradoras::Akad::Erro => e
    falhou(e)
  end

  private

  def conferir(cnpj)
    return recusar('empresas_demais', TEXTO_DEMAIS) if SeguroGarantia::EmpresaDaGarantia.demais?(conversa, cnpj)

    JSON.generate(resposta(empresa(cnpj)))
  end

  # A pessoa física que chega pedindo seguro garantia (#3991): aqui é só para empresa.
  def recusa_do_numero
    return recusar('cpf_no_lugar_do_cnpj', TEXTO_DO_CPF, faltando: %w[cnpj_da_empresa]) if cpf?

    recusar('dados_da_garantia', TEXTO_DO_CNPJ, faltando: %w[cnpj_da_empresa])
  end

  def cpf?
    digitos = params['cnpj_da_empresa'].to_s.delete('^0-9')
    digitos.length == SeguroGarantia::PedidoDeGarantia::CPF && Autonomia::FerramentasProntas::Fontes::Cpf.valido?(digitos)
  end

  def resposta(conferida)
    nota_da_empresa(conferida) unless conferida.situacao == :pode_cotar
    corpo = { situacao: conferida.situacao, empresa: conferida.dados['nome'] }
    corpo[:peca] = ['o último balanço da empresa'] if conferida.situacao == :precisa_da_equipe && conferida.balanco_ajuda?
    corpo[:valor_cabe] = conferida.cabe?(valor) if conferida.situacao == :pode_cotar && valor
    corpo
  end

  def valor
    BigDecimal(params['valor_da_garantia'].to_s, exception: false)
  end
end
