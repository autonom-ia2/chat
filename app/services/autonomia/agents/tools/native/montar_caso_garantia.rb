# MONTAR O CASO PARA A EQUIPE (#3991, PR 3): aditivo, adiantamento, Justiça, consórcio e as outras garantias que o agente não cota.
# O agente chama a cada dado novo: a ferramenta diz qual é o próximo, um por vez, e o que o documento já trouxe não é pedido. Com tudo,
# ou com o que falta marcado como "ele não tem", o caso vai à equipe numa nota privada (`CasoParaAEquipe`, `NotaDoCaso`), e o agente
# passa a conversa.
class Autonomia::Agents::Tools::Native::MontarCasoGarantia < Autonomia::Agents::Tools::Native::Base
  include Autonomia::Agents::Tools::Native::SeguroGarantia::Ferramenta

  Caso = Autonomia::Agents::Tools::Native::SeguroGarantia::CasoParaAEquipe
  Falhas = Autonomia::Agents::Tools::Native::SeguroGarantia::FalhasDaGarantia
  CasoGuardado = Autonomia::Agents::Tools::Native::SeguroGarantia::CasoGuardado

  TEXTO_DO_CASO = 'Diga qual é o caso, por um dos nomes da lista. Se nenhum serve, use outra.'.freeze
  # O nome errado em nao_tem sumia em silêncio, e o agente pedia de novo o que o cliente disse não ter (teste com IA, 18/12/2026).
  TEXTO_DO_NAO_TEM = 'Nada foi feito: em nao_tem vale só o nome que veio em falta, e %<errados>s não é um deles. Os nomes: %<aceitos>s. ' \
                     'Chame de novo com o nome certo.'.freeze
  # O que pedir, uma coisa por vez. O cliente não tem: chame de novo com o item em nao_tem, e ele vai à equipe como pendente.
  PEDIR = {
    'aditivo' => 'o aditivo (ou o apostilamento) que mudou o contrato',
    'contrato_original' => 'o contrato original, de antes do aditivo',
    'apolice_atual' => 'a última apólice desse contrato, a que vai ser ajustada',
    'pedido_ou_contrato' => 'o pedido de compra, ou o contrato com a regra do adiantamento',
    'contrato' => 'o contrato',
    'edital_ou_contrato' => 'o edital ou o contrato',
    'decisao' => 'a decisão ou o despacho que pede a garantia',
    'cnpj_da_empresa' => 'o CNPJ da empresa dele',
    'quem_pede' => 'quem está pedindo a garantia (o nome, e o CNPJ se tiver)',
    'valor' => 'quanto a garantia precisa cobrir',
    'entregar_ate' => 'até quando ele precisa entregar a garantia'
  }.freeze
  TEXTO_PEDIR = 'O caso ainda não está pronto para a equipe. Peça ao cliente só isto, numa pergunta curta: %<o_que>s. Se for um papel, ' \
                'diga que pode ser PDF, Word ou foto. Ele não tem ou não sabe: chame de novo com %<falta>s em nao_tem, sem insistir.'.freeze
  TEXTO_PRONTO = 'O caso foi para a equipe numa nota privada, com os documentos, os números, os valores, os prazos e o que falta. Diga ao ' \
                 'cliente, em uma ou duas frases: que este tipo de garantia a equipe cota com ele, que ela já recebeu tudo o que ele ' \
                 'mandou, e o próximo passo e de quem depende. %<pendente>sNão prometa prazo, preço nem que a seguradora aceita. Passe a ' \
                 'conversa para a equipe.'.freeze
  TEXTO_PENDENTE = 'Ainda falta, com ele: %<lista>s. Diga que ele manda aqui quando tiver. '.freeze
  TEXTO_SEM_NOTA = 'A nota para a equipe não foi salva agora. Passe a conversa assim mesmo: a equipe lê o que ele mandou aqui. Diga ao ' \
                   'cliente que a equipe cota este tipo com ele, sem prometer prazo.'.freeze

  PARAMETROS = [
    { 'name' => 'caso', 'type' => 'string', 'required' => true, 'enum' => Caso::CASOS,
      'description' => 'Que garantia é. judicial_civel, judicial_fiscal e execucao_trabalhista: só a garantia num processo que ' \
                       'cotar_seguro_garantia não aceita (a ação não está na lista dela, o acréscimo passa de 30% ou o ' \
                       'cliente não tem o número do processo). adiantamento: só quando a cotação manda para a ' \
                       'equipe. contrato_em_andamento: a do contrato que começou há mais de dois meses, ' \
                       'quando a leitura ou a cotação avisam. outra: nenhuma das anteriores.' },
    { 'name' => 'quem_fala', 'type' => 'string', 'required' => false, 'enum' => Caso::QUEM_FALA,
      'description' => 'Quem está na conversa: a própria empresa, ou quem cuida dela.' },
    { 'name' => 'empresa', 'type' => 'string', 'required' => false,
      'description' => 'O nome da empresa que precisa da garantia, só quando nenhum documento lido traz a empresa ou o cliente disse ' \
                       'que é outra. Escrito de outro jeito, o mesmo nome sai duas vezes na nota.' },
    { 'name' => 'cnpj_da_empresa', 'type' => 'string', 'required' => false, 'description' => 'O CNPJ dela, como o cliente disse.' },
    { 'name' => 'quem_pede', 'type' => 'string', 'required' => false,
      'description' => 'Quem exige a garantia (o órgão, a empresa contratante, o juízo ou a parte do processo), só quando nenhum ' \
                       'documento lido traz quem pede ou o cliente disse que é outro. Escrito de outro jeito, o mesmo nome sai duas vezes ' \
                       'na nota.' },
    { 'name' => 'cnpj_de_quem_pede', 'type' => 'string', 'required' => false, 'description' => 'O CNPJ de quem exige, se o cliente disse.' },
    { 'name' => 'valor', 'type' => 'number', 'required' => false,
      'description' => 'Quanto a garantia precisa cobrir, em reais, se o cliente disse. O que está nos documentos lidos não precisa vir aqui.' },
    { 'name' => 'base_do_valor', 'type' => 'string', 'required' => false,
      'description' => 'Sobre o que o valor é, como o cliente disse: "5% do contrato", "o valor da causa".' },
    { 'name' => 'inicio', 'type' => 'string', 'required' => false, 'description' => 'AAAA-MM-DD. Quando o contrato ou a garantia começa.' },
    { 'name' => 'fim', 'type' => 'string', 'required' => false, 'description' => 'AAAA-MM-DD. Até quando o contrato vale.' },
    { 'name' => 'garantia_ate', 'type' => 'string', 'required' => false,
      'description' => 'AAAA-MM-DD. Até quando a garantia precisa valer, se o cliente disse.' },
    { 'name' => 'entregar_ate', 'type' => 'string', 'required' => false,
      'description' => 'AAAA-MM-DD. Até quando ele precisa entregar a garantia a quem pediu.' },
    { 'name' => 'numeros', 'type' => 'array', 'required' => false,
      'description' => 'Os números que o cliente disse ou que você viu numa foto: contrato, licitação, processo, aditivo, apólice ' \
                       'anterior. Nunca CPF de pessoa.',
      'items' => { 'properties' => [{ 'name' => 'de', 'type' => 'string', 'enum' => Caso::NUMEROS },
                                    { 'name' => 'numero', 'type' => 'string' }] } },
    { 'name' => 'coberturas_exigidas', 'type' => 'array', 'items' => 'string', 'required' => false,
      'description' => 'O que a garantia precisa cobrir, pelo que o cliente disse ou a foto mostra: ações trabalhistas, multas.' },
    { 'name' => 'documentos_vistos', 'type' => 'array', 'required' => false,
      'description' => 'Os documentos que você viu em foto, ou o PDF ou Word que não deu para ler e que o cliente disse o que é. Os lidos ' \
                       'por ler_edital_garantia não precisam vir aqui. Na descrição, nunca CPF de pessoa.',
      'items' => { 'properties' => [{ 'name' => 'tipo', 'type' => 'string', 'enum' => Caso::TIPOS },
                                    { 'name' => 'descricao', 'type' => 'string' }] } },
    { 'name' => 'o_que_o_cliente_contou', 'type' => 'string', 'required' => false,
      'description' => 'Em até duas frases, o que ele precisa e o que mudou (valor, prazo, os dois), pelo que ele disse ou você leu. ' \
                       'Nunca CPF de pessoa.' },
    { 'name' => 'nao_tem', 'type' => 'array', 'required' => false, 'items' => 'string',
      'description' => 'O que você já pediu e ele disse que não tem ou não sabe, pelo nome que veio em falta. Vai à equipe como ' \
                       'pendente, e não é pedido de novo.' },
    { 'name' => 'arquivos_do_caso', 'type' => 'array', 'required' => false, 'items' => 'string',
      'description' => 'Só quando a conversa tem arquivos de outra garantia: os nomes dos arquivos deste caso, como vieram em ' \
                       'arquivo_lido ou outros_arquivos. Senão, null, e todos os arquivos do cliente entram.' },
    { 'name' => 'entregar_agora', 'type' => 'boolean', 'required' => false,
      'description' => 'true quando ele pede uma pessoa ou não pode esperar: o caso vai à equipe com o que já tem.' }
  ].freeze

  class << self
    include Autonomia::Agents::Tools::Native::PortaDoContratado

    # ESCREVE: deixa a nota privada para a equipe.
    def escreve? = true

    def slug
      'montar_caso_garantia'
    end

    def tool_name
      'Montar o caso para a equipe'
    end

    def description
      'Para a garantia que você não cota (aditivo de contrato que já tem garantia, manutenção, adicional, consórcio, imóvel na ' \
        'planta, contrato que começou há mais de dois meses, processo que cotar_seguro_garantia não aceita, ou outra): diz o ' \
        'próximo dado a pedir, um por vez, e, com o caso completo, deixa para a equipe uma nota com os documentos, os números, as ' \
        'partes, os valores, os prazos e o que falta. Lê sozinha os PDFs e Words que já passaram por ler_edital_garantia. Chame de ' \
        'novo a cada dado ou documento novo.'
    end

    def params
      PARAMETROS
    end
  end

  def call
    return error('garantia_sem_conversa') if conversa.nil?

    dados = params
    return recusar('dados_da_garantia', TEXTO_DO_CASO, faltando: %w[caso]) unless Caso::CASOS.include?(dados['caso'])
    return recusar('dados_da_garantia', texto_do_nao_tem(dados), faltando: %w[nao_tem]) if nao_tem_errado(dados).any?

    caso = Caso.new(conversa: conversa, dados: CasoGuardado.juntar(conversa, dados))
    return pedir(caso.a_pedir.first) if caso.a_pedir.any? && dados['entregar_agora'] != true

    entregar(caso)
  end

  private

  def nao_tem_errado(dados)
    Array(dados['nao_tem']).map(&:to_s) - Caso::FALTAS
  end

  def texto_do_nao_tem(dados)
    format(TEXTO_DO_NAO_TEM, errados: nao_tem_errado(dados).join(', '), aceitos: Caso::FALTAS.join(', '))
  end

  def pedir(falta)
    JSON.generate(pronto: false, falta: falta, o_que_fazer: format(TEXTO_PEDIR, o_que: PEDIR.fetch(falta), falta: falta))
  end

  def entregar(caso)
    deixar_nota(caso)
    return JSON.generate(pronto: true, o_que_fazer: TEXTO_SEM_NOTA) unless Falhas.avisada?(conversa, 'caso', caso.assunto)

    pendente = (format(TEXTO_PENDENTE, lista: caso.faltas.map { |falta| PEDIR.fetch(falta) }.join('; ')) if caso.faltas.any?)
    JSON.generate(pronto: true, o_que_fazer: format(TEXTO_PRONTO, pendente: pendente.to_s))
  end

  # No idioma da conta, uma vez por versão do caso. O texto é montado fora do `NotaNaHora`, que engole qualquer erro: um defeito
  # na montagem estoura aqui, e não vira em silêncio "a nota não foi salva".
  def deixar_nota(caso)
    texto = I18n.with_locale(conversa.account.locale.presence || I18n.default_locale) do
      Autonomia::Agents::Tools::Native::SeguroGarantia::NotaDoCaso.new(caso).texto
    end
    Autonomia::Insurance::NotaNaHora.postar(conversa, texto, chave: Falhas.chave_da_nota(conversa, 'caso', caso.assunto))
  end
end
