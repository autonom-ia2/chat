# EMITIR SEGURO GARANTIA (#3967): o passo que cria a apólice e os boletos na Akad. Só roda com a minuta já na conversa e o "sim" do
# cliente ao resumo. A trava contra a segunda emissão, e a ordem das etapas na Akad, são de `SeguroGarantia::Emissao`.
#
# A conversa pode ter mais de uma garantia cotada: o número da minuta diz qual o cliente aceitou, e só vale a cotação mais nova
# de cada garantia.
class Autonomia::Agents::Tools::Native::EmitirSeguroGarantia < Autonomia::Agents::Tools::Native::Base
  include Autonomia::Agents::Tools::Native::SeguroGarantia::Ferramenta

  SeguroGarantia = Autonomia::Agents::Tools::Native::SeguroGarantia
  Minuta = SeguroGarantia::EntregaDaMinuta
  Cotacao = Autonomia::Agents::CotacaoDeGarantia
  Codigos = Autonomia::Seguradoras::Akad::Codigos
  # O erro da proposta em que nada foi emitido e o caminho é o mesmo da cotação.
  FALHAS_COMUNS = [Codigos::ACESSO_RECUSADO, Codigos::SEM_PERMISSAO, Codigos::INDISPONIVEL].freeze

  # O estado da emissão que não saiu -> quem responde.
  NAO_EMITIU = { em_andamento: :em_andamento, em_conferencia: :incerta, vencida: :vencida, preco_mudou: :vencida,
                 cliente_mudou: :interrompida, de_outra_conversa: :com_a_equipe, irma_em_duvida: :com_a_equipe,
                 pendente: :com_a_equipe }.freeze

  TEXTO_SEM_COTACAO = 'Não há cotação com esse número de minuta nesta conversa, ou já existe uma mais nova desta garantia. Use o ' \
                      'numero_da_minuta da última cotação. Se não houver, cote primeiro.'.freeze
  TEXTO_SEM_SIM = 'Nada foi emitido. Antes, diga ao cliente o resumo (empresa, quem pede, valor garantido, datas, parcelas e ' \
                  'preço), espere o sim e chame de novo com resumo_confirmado true.'.freeze
  TEXTO_SEM_MINUTA = 'Nada foi emitido: a minuta desta cotação ainda não chegou ao cliente, e está saindo agora. Peça para ele ' \
                     'conferir e, com o sim, chame de novo.'.freeze
  TEXTO_CLIENTE_ESCREVEU = 'O cliente escreveu de novo antes de a emissão sair, e nada foi emitido. Se a mensagem dele vier a seguir, ' \
                           'leia, e só chame de novo se ele ainda quiser emitir. Se não vier, não responda por este turno.'.freeze
  TEXTO_MINUTA_FALHOU = 'Nada foi emitido: a minuta não saiu da seguradora, e sem ela o cliente não tem como conferir. Diga que a ' \
                        'equipe manda a minuta e conclui, e passe a conversa. A nota para a equipe já foi deixada.'.freeze
  TEXTO_DOS_DADOS = 'Nada foi emitido. Falta, ou não vale: %<campos>s. As parcelas são uma das opções da cotação. Peça só isso e ' \
                    'chame de novo.'.freeze
  TEXTO_DA_EQUIPE = 'situacao: precisa_da_equipe. Nada foi emitido agora. Diga ao cliente em uma frase que a equipe conclui essa ' \
                    'parte com ele e passe a conversa. Não diga o motivo. A nota para a equipe já foi deixada.'.freeze
  TEXTO_VENCIDA = 'Nada foi emitido: a cotação venceu ou o preço mudou. Cote de novo com os mesmos dados, diga o preço novo e peça ' \
                  'o sim de novo.'.freeze
  TEXTO_EM_ANDAMENTO = 'A emissão desta garantia já está em andamento. Não chame de novo neste turno. Diga ao cliente que está ' \
                       'saindo e que você avisa.'.freeze
  TEXTO_INCERTA = 'situacao: em_conferencia. A seguradora não confirmou a emissão, e ela pode ter saído. NÃO chame de novo e não ' \
                  'diga que emitiu nem que falhou. Diga ao cliente que a seguradora está confirmando e que ele recebe por aqui. A ' \
                  'nota para a equipe já foi deixada.'.freeze
  TEXTO_RECUSADA = 'A seguradora não concluiu a emissão, e nada foi emitido. Não tente de novo. Diga ao cliente em uma frase que a ' \
                   'equipe conclui com ele e passe a conversa. A nota para a equipe já foi deixada.'.freeze

  class << self
    include Autonomia::Agents::Tools::Native::PortaDoContratado

    def escreve? = true

    def slug
      'emitir_seguro_garantia'
    end

    def tool_name
      'Emitir seguro garantia'
    end

    def description
      'Emite a apólice do seguro garantia e gera os boletos. Não tem volta: só chame depois que o cliente recebeu a minuta, ouviu o ' \
        'resumo com o preço e disse sim. Uma vez por garantia. Nunca chame de novo quando a resposta for em_conferencia.'
    end

    def args_registraveis
      %w[parcelas resumo_confirmado]
    end

    def params
      [{ 'name' => 'numero_da_minuta', 'type' => 'string', 'required' => true,
         'description' => 'O numero_da_minuta da cotação que o cliente aceitou.' },
       { 'name' => 'parcelas', 'type' => 'integer', 'required' => true,
         'description' => 'Em quantas vezes o cliente quer pagar, entre as opções da cotação. À vista é 1.' },
       { 'name' => 'email', 'type' => 'string', 'required' => true,
         'description' => 'E-mail do cliente, para a seguradora avisar da apólice e dos boletos.' },
       { 'name' => 'resumo_confirmado', 'type' => 'boolean', 'required' => true,
         'description' => 'true só se o cliente disse sim ao resumo depois de ele ser dito nesta conversa.' }]
    end
  end

  def call
    return error('garantia_sem_conversa') if conversa.nil?
    return recusar('sem_cotacao_de_garantia', TEXTO_SEM_COTACAO, faltando: %w[numero_da_minuta]) if cotacao.nil?

    recusa_dos_dados || recusa_da_cotacao || recusa_da_minuta || responder(emitir)
  end

  private

  def cotacao
    @cotacao ||= Cotacao.vigentes_da_conversa(conversa.id, agent.id)
                        .find { |vigente| vigente.cotacao['numero'].to_s == params['numero_da_minuta'].to_s.strip }
  end

  def recusa_dos_dados
    return recusar('emissao_sem_confirmacao', TEXTO_SEM_SIM) unless params['resumo_confirmado'] == true

    faltando = []
    faltando << 'parcelas' unless cotacao.parcela?(parcelas)
    faltando << 'email' unless ValidEmail2::Address.new(email).valid?
    sem_os_dados(faltando) if faltando.any?
  end

  # O que já se sabia na cotação: a Akad não emitiria, ou não emitiria por aqui.
  def recusa_da_cotacao
    return com_a_equipe if cotacao.cotacao['pendente'] || cotacao.cotacao['garantia'].to_h.values_at('contragarantia', 'pessoa').any?

    cliente_escreveu if sim.mensagem_nova?
  end

  # Na conversa e ainda saindo, a minuta não é marcada de novo: o cliente a receberia duas vezes. Com responsável na conversa ela sai
  # como nota privada e nunca chega ao cliente: quem conclui é a equipe.
  def recusa_da_minuta
    return recusa_do_sim if Minuta.saiu?(cotacao)
    return recusar('minuta_nao_entregue', TEXTO_SEM_MINUTA) if Minuta.mensagem(cotacao)
    return com_a_equipe if responsavel

    unless Minuta.garantir(cliente, cotacao)
      nota('minuta_nao_saiu', cotacao.id, numero: cotacao.cotacao['numero'])
      return recusar('minuta_nao_entregue', TEXTO_MINUTA_FALHOU)
    end
    delivery.trocar_cartao(Minuta.cartao(cotacao))
    recusar('minuta_nao_entregue', TEXTO_SEM_MINUTA)
  end

  def recusa_do_sim
    recusar('emissao_sem_confirmacao', TEXTO_SEM_SIM) unless sim.depois_de?(Minuta.mensagem(cotacao))
  end

  def sim
    @sim ||= SeguroGarantia::SimDoCliente.new(delivery)
  end

  def cliente_escreveu
    recusar('turno_superado', TEXTO_CLIENTE_ESCREVEU)
  end

  def emitir
    @responsavel = responsavel
    SeguroGarantia::Emissao.new(cotacao: cotacao, cliente: cliente)
                           .emitir(parcelas: parcelas, email: email, aceite: aceite, ainda_quer: -> { !equipe_assumiu? && !sim.mensagem_nova? })
  end

  def interrompida
    equipe_assumiu? ? com_a_equipe : cliente_escreveu
  end

  # A proposta leva até um minuto, e nele alguém da equipe pode ter entrado na conversa.
  def equipe_assumiu?
    responsavel.present? && responsavel != @responsavel
  end

  def responsavel
    Conversation.where(id: conversa.id).pick(:assignee_id)
  end

  # O registro do sim, com o preço que o cliente aceitou. Sem o e-mail.
  def aceite
    sim.registro.merge('preco' => cotacao.cotacao['preco'],
                       'parcela' => cotacao.cotacao['parcelas'].find { |parcela| parcela['vezes'] == parcelas })
  end

  def responder(resultado)
    return emitida(resultado) if %i[emitida ja_emitida].include?(resultado.estado)

    return recusada(resultado.erro) if resultado.estado == :recusada

    send(NAO_EMITIU.fetch(resultado.estado))
  end

  def em_andamento
    recusar('emissao_em_andamento', TEXTO_EM_ANDAMENTO)
  end

  # Na já emitida, o valor é o da cotação que deu origem à apólice, e não o de uma cotação mais nova.
  def emitida(resultado)
    Autonomia::Agents::Contratados::AcompanharGarantiaJob.depois_de_emitir(cotacao)
    origem = resultado.estado == :ja_emitida ? resultado.cotacao : cotacao
    JSON.generate({ situacao: 'emitida', ja_estava_emitida: (true if resultado.estado == :ja_emitida), certificado: resultado.certificado,
                    valor_garantido: (SeguroGarantia::ResumoDaGarantia.da_cotacao(origem, fuso)[:valor_garantido] if origem),
                    primeiro_vencimento: primeiro_vencimento(resultado.certificado) }.compact)
  end

  # Só informa: a apólice já saiu, e a Akad sem resposta aqui não muda nada.
  def primeiro_vencimento(certificado)
    vencimento = cliente.boletos(certificado).first&.fetch('vencimento')
    SeguroGarantia::ResumoDaGarantia.dia(vencimento) if vencimento
  rescue Autonomia::Seguradoras::Akad::Erro, Date::Error
    nil
  end

  def incerta
    nota('emissao_incerta', cotacao.id, numero: cotacao.cotacao['numero'])
    recusar('emissao_incerta', TEXTO_INCERTA)
  end

  # A cotação com o preço antigo não pode voltar como repetida: passa a valer como vencida.
  def vencida
    cotacao.update!(expira_em: Time.current)
    recusar('cotacao_de_garantia_vencida', TEXTO_VENCIDA)
  end

  def recusada(erro)
    return com_a_equipe if erro.codigo == Codigos::PESSOA_FISICA
    return falhou(erro) if FALHAS_COMUNS.include?(erro.codigo)

    nota('emissao_recusada', cotacao.id, numero: cotacao.cotacao['numero'])
    recusar('emissao_recusada', TEXTO_RECUSADA)
  end

  def com_a_equipe
    nota('emissao_com_a_equipe', cotacao.id, numero: cotacao.cotacao['numero'])
    recusar('emissao_com_a_equipe', TEXTO_DA_EQUIPE)
  end

  def sem_os_dados(faltando)
    recusar('dados_da_emissao', format(TEXTO_DOS_DADOS, campos: faltando.join(', ')), faltando: faltando)
  end

  def parcelas
    params['parcelas']
  end

  def email
    params['email'].to_s.strip
  end
end
