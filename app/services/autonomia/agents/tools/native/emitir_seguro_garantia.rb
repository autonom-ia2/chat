# EMITIR SEGURO GARANTIA (#3967): o passo que cria a apólice e os boletos na Akad. Só roda com a minuta já na conversa e o "sim" do
# cliente ao resumo. A trava contra a segunda emissão, e a ordem das etapas na Akad, são de `SeguroGarantia::Emissao`.
#
# A conversa pode ter mais de uma garantia cotada: o número da minuta diz qual o cliente aceitou, e só vale a cotação mais nova
# de cada garantia.
class Autonomia::Agents::Tools::Native::EmitirSeguroGarantia < Autonomia::Agents::Tools::Native::Base
  include Autonomia::Agents::Tools::Native::SeguroGarantia::Ferramenta
  include Autonomia::Agents::Tools::Native::SeguroGarantia::TextosDaEmissao
  include Autonomia::Agents::Tools::Native::SeguroGarantia::SupostosNaEmissao

  SeguroGarantia = Autonomia::Agents::Tools::Native::SeguroGarantia
  Minuta = SeguroGarantia::EntregaDaMinuta
  Cotacao = Autonomia::Agents::CotacaoDeGarantia
  Codigos = Autonomia::Seguradoras::Akad::Codigos
  # O erro da proposta em que nada foi emitido e o caminho é o mesmo da cotação.
  FALHAS_COMUNS = [Codigos::ACESSO_RECUSADO, Codigos::SEM_PERMISSAO, Codigos::INDISPONIVEL].freeze
  # A minuta que o canal não aceitou até aqui não vai mais sozinha.
  ESPERA_DA_MINUTA = 10.minutes

  # O estado da emissão que não saiu -> quem responde.
  NAO_EMITIU = { em_andamento: :em_andamento, vencida: :vencida, preco_mudou: :vencida,
                 cliente_mudou: :interrompida, de_outra_conversa: :com_a_equipe, irma_em_duvida: :com_a_equipe,
                 pendente: :com_a_equipe }.freeze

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
      %w[parcelas resumo_confirmado supostos_confirmados]
    end

    def params
      [{ 'name' => 'numero_da_minuta', 'type' => 'string', 'required' => true,
         'description' => 'O numero_da_minuta da cotação que o cliente aceitou.' },
       { 'name' => 'valor_garantido', 'type' => 'number', 'required' => true,
         'description' => 'O valor garantido do resumo a que o cliente disse sim, em reais, só o número.' },
       { 'name' => 'parcelas', 'type' => 'integer', 'required' => true,
         'description' => 'Em quantas vezes o cliente quer pagar, entre as opções da cotação. À vista é 1.' },
       { 'name' => 'email', 'type' => 'string', 'required' => true,
         'description' => 'E-mail do cliente, para a seguradora avisar da apólice e dos boletos.' },
       { 'name' => 'resumo_confirmado', 'type' => 'boolean', 'required' => true,
         'description' => 'true só se o cliente disse sim ao resumo depois de ele ser dito nesta conversa.' },
       { 'name' => 'supostos_confirmados', 'type' => 'boolean', 'required' => false,
         'description' => 'Só quando a cotação tem supostos: true se o resumo disse cada um deles e o cliente confirmou. Senão, null.' }]
    end
  end

  def call
    return error('garantia_sem_conversa') if conversa.nil?
    return recusar('sem_cotacao_de_garantia', TEXTO_SEM_COTACAO, faltando: %w[numero_da_minuta]) if cotacao.nil?

    recusa_dos_dados || recusa_da_cotacao || supostos_abertos || recusa_da_minuta || responder(emitir)
  end

  private

  def cotacao
    @cotacao ||= Cotacao.vigentes_da_conversa(conversa.id, agent.id)
                        .find { |vigente| vigente.cotacao['numero'].to_s == params['numero_da_minuta'].to_s.strip }
  end

  # Aviso do sistema (o lembrete de vencimento, #3991) nunca vira emissão, como a proposta da viagem: nada vai à Akad.
  def recusa_dos_dados
    return recusar('emissao_turno_de_evento', TEXTO_TURNO_DE_EVENTO) if delivery.try(:turno_de_evento?)
    return recusar('emissao_sem_confirmacao', TEXTO_SEM_SIM) unless params['resumo_confirmado'] == true
    return recusar('emissao_sem_confirmacao', TEXTO_OUTRO_VALOR) unless mesmo_valor?

    faltando = []
    faltando << 'parcelas' unless cotacao.parcela?(parcelas)
    faltando << 'email' unless ValidEmail2::Address.new(email).valid?
    sem_os_dados(faltando) if faltando.any?
  end

  def com_a_equipe?
    cotacao.cotacao['garantia'].to_h.values_at(*SeguroGarantia::ResumoDaGarantia::COM_A_EQUIPE).any? ||
      SeguroGarantia::CotacaoDaGarantia.trocada?(cotacao)
  end

  # Com duas garantias na conversa, o número trocado pelo modelo emitiria a que o cliente não aceitou.
  def mesmo_valor?
    BigDecimal(params['valor_garantido'].to_s, exception: false) == BigDecimal(cotacao.cotacao['valor_garantido'].to_s, exception: false)
  end

  # O que já se sabia na cotação: a Akad não emitiria, ou não emitiria por aqui.
  def recusa_da_cotacao
    return com_a_equipe if cotacao.cotacao['pendente'] || com_a_equipe?

    cliente_escreveu if sim.mensagem_nova?
  end

  # Na conversa e ainda saindo, a minuta não é marcada de novo: o cliente a receberia duas vezes. Com responsável na conversa ela sai
  # como nota privada e nunca chega ao cliente: quem conclui é a equipe.
  def recusa_da_minuta
    return recusa_do_sim if Minuta.saiu?(cotacao)
    # A minuta vencida ou trocada por outra não sai: a emissão responde se a garantia já saiu ou se cota de novo.
    return if cotacao.vencida?

    saindo = Minuta.mensagem(cotacao)
    return minuta_saindo(saindo) if saindo
    return com_a_equipe if responsavel
    return minuta_falhou unless Minuta.garantir(cliente, cotacao)

    delivery.trocar_cartao(Minuta.cartao(cotacao))
    recusar('minuta_nao_entregue', TEXTO_SEM_MINUTA)
  end

  # O "sim" de agora é de antes de ele ver o PDF: quando a minuta chegar, só vale outro.
  def minuta_saindo(saindo)
    return minuta_falhou if saindo.created_at < ESPERA_DA_MINUTA.ago

    # Relida sob o lock: a recusa do canal gravada no marco dos supostos (SimDoCliente.recusa_do_canal) não se perde.
    cotacao.with_lock { cotacao.update!(cotacao: cotacao.cotacao.merge('sim_depois_de' => sim.ultima_mensagem)) }
    recusar('minuta_nao_entregue', TEXTO_SEM_MINUTA)
  end

  def minuta_falhou
    nota('minuta_nao_saiu', cotacao.id, numero: cotacao.cotacao['numero'])
    recusar('minuta_nao_entregue', TEXTO_MINUTA_FALHOU)
  end

  def recusa_do_sim
    minuta = Minuta.mensagem(cotacao)
    return if sim.depois_de?(minuta.id, cotacao.cotacao['sim_depois_de'].to_i) && sim.depois_de_chegar?(minuta)

    recusar('emissao_sem_confirmacao', TEXTO_SEM_SIM)
  end

  def sim
    @sim ||= SeguroGarantia::SimDoCliente.new(delivery)
  end

  def cliente_escreveu
    recusar('turno_superado', TEXTO_CLIENTE_ESCREVEU)
  end

  def emitir
    SeguroGarantia::Emissao.new(cotacao: cotacao, cliente: cliente)
                           .emitir(parcelas: parcelas, email: email, telefone: telefone, aceite: aceite,
                                   ainda_quer: -> { !equipe_assumiu? && !sim.mensagem_nova? && !supostos_caiu? })
  end

  # O número do WhatsApp da conversa, para o segurado sem telefone na Receita (#4017). Sem DDI do Brasil, sai vazio e a Akad recusa.
  def telefone
    digitos = conversa.contact&.phone_number.to_s.delete('^0-9')
    SeguroGarantia::QuemPede.telefone(digitos.length > 11 ? digitos.delete_prefix('55') : digitos)
  end

  # Com a pergunta dos supostos que deixou de valer no meio (o canal recusou um bloco dela depois), a pergunta volta.
  def interrompida = equipe_assumiu? ? com_a_equipe : (supostos_abertos || cliente_escreveu)

  # Alguém da equipe pode ter entrado na conversa enquanto o modelo respondia, ou no minuto que a proposta leva.
  def equipe_assumiu?
    responsavel.present?
  end

  def responsavel
    Conversation.where(id: conversa.id).pick(:assignee_id)
  end

  # O registro do sim, com o preço que o cliente aceitou. Sem o e-mail.
  def aceite
    sim.registro.merge('preco' => cotacao.cotacao['preco'], 'supostos' => cotacao.cotacao.dig('garantia', 'supostos').presence,
                       'parcela' => cotacao.cotacao['parcelas'].find { |parcela| parcela['vezes'] == parcelas })
  end

  def responder(resultado)
    return emitida(resultado) if %i[emitida ja_emitida].include?(resultado.estado)

    return recusada(resultado.erro) if resultado.estado == :recusada
    return incerta(resultado.cotacao || cotacao) if resultado.estado == :em_conferencia

    send(NAO_EMITIU.fetch(resultado.estado))
  end

  def em_andamento
    recusar('emissao_em_andamento', TEXTO_EM_ANDAMENTO)
  end

  # Na já emitida, o valor é o da cotação que deu origem à apólice, e não o de uma cotação mais nova. Com outro nome, pode ser outra
  # garantia: o cliente ficaria sem ela achando que já tem.
  def emitida(resultado)
    Autonomia::Agents::Contratados::AcompanharGarantiaJob.depois_de_emitir(cotacao)
    origem = resultado.estado == :ja_emitida ? resultado.cotacao : cotacao
    return com_a_equipe if origem && !mesmo_nome?(origem)

    JSON.generate({ situacao: 'emitida', ja_estava_emitida: (true if resultado.estado == :ja_emitida), certificado: resultado.certificado,
                    valor_garantido: (SeguroGarantia::ResumoDaGarantia.da_cotacao(origem, fuso)[:valor_garantido] if origem),
                    primeiro_vencimento: primeiro_vencimento(resultado.certificado) }.compact)
  end

  def mesmo_nome?(origem)
    SeguroGarantia::OutraGarantia.mesmo_nome?(*[cotacao, origem].map { |uma| uma.cotacao['garantia'].to_h['outra_garantia'] })
  end

  # Só informa: a apólice já saiu, e a Akad sem resposta aqui não muda nada. A lista pode vir incompleta ou trazer outro parcelamento:
  # só vale a parcela 1 do que foi emitido.
  def primeiro_vencimento(certificado)
    vezes = Autonomia::Agents::EmissaoDeGarantia.where(account_id: account.id, certificado: certificado).pick(:parcelas)
    vencimento = cliente.boletos(certificado).find { |boleto| boleto.values_at('parcela', 'de') == [1, vezes] }&.fetch('vencimento')
    SeguroGarantia::ResumoDaGarantia.dia(vencimento) if vencimento
  rescue Autonomia::Seguradoras::Akad::Erro, ActiveRecord::ActiveRecordError, Date::Error
    nil
  end

  # `origem`: a cotação que foi à emissão, e não uma mais nova da mesma garantia. É ela que a equipe procura na Akad.
  def incerta(origem)
    nota('emissao_incerta', origem.id, numero: origem.cotacao['numero'])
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

  # Com o número trocado, a nota diz os dois: a equipe procura no portal a garantia do número de antes.
  def com_a_equipe
    garantia = cotacao.cotacao['garantia'].to_h
    falha = garantia['numero_anterior'] ? 'emissao_numero_trocado' : 'emissao_com_a_equipe'
    nota(falha, cotacao.id, numero: cotacao.cotacao['numero'], anterior: garantia['numero_anterior'], documento: garantia['numero_do_documento'])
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
