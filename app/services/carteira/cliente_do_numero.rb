# Quem é o cliente que escreve deste número, para o agente responder sobre os seguros dele (#4030, #4066). Há dois jeitos:
#
# 1. PELA FICHA (`da_ficha`; decisão do Rodrigo em 23/12/2026, com o risco do telefone cadastrado errado): o número é o
#    telefone da ficha em que a corretora guardou os seguros. Ele não prova nada: os seguros dessa ficha são dele, e os da
#    empresa também, quando é ela a pessoa do seguro. Trabalhar na empresa não basta: o vínculo da ficha com a empresa também
#    nasce sozinho, do e-mail que a pessoa diz na conversa. O número que entrou na ficha por junção não vale: tem de ser o
#    telefone dela.
# 2. PELO CPF: ele diz o CPF e mais um dado, a data de nascimento ou a placa. Batendo os dois com um seguro da conta, o número
#    fica reconhecido (Carteira::Confirmacao).
#
# - A confirmação vale para o número, não para a ficha, e deixa de valer depois de SEM_CONVERSA sem mensagem dele: o número
#   pode ter mudado de dono.
# - O CPF tem de ter vindo deste número (`dito?`), escrito, ditado em áudio ou em foto de documento, desde o último intervalo
#   maior que SEM_CONVERSA. O modelo lê o histórico da ficha inteira, e o CPF que está lá pode ser de outra pessoa.
# - Depois de ERROS_MAXIMOS tentativas que não batem em JANELA_DOS_ERROS, recusa sem conferir. O que está fora da forma é
#   erro de digitação: não conta.
# - `:nao_bateu` é uma resposta só: o CPF sem seguro, o seguro sem o segundo dado e o dado errado. Quem pergunta não fica
#   sabendo se existe seguro com aquele CPF.
# - Só CPF. O CNPJ e a placa de uma empresa são públicos, e não provam que a pessoa fala por ela: fora da ficha, a equipe
#   responde.
#
# Nenhum número vai para log.
class Carteira::ClienteDoNumero
  SEM_CONVERSA = 365.days
  ERROS_MAXIMOS = 5
  JANELA_DOS_ERROS = 1.hour
  MENSAGENS_LIDAS = 200
  # As fotos mais novas em que o CPF é procurado quando ele não está escrito. Cada uma é lida uma vez só, e o cliente espera.
  FOTOS_LIDAS = 3
  PRAZO_DAS_FOTOS = 20.seconds
  # O que a plataforma já leu do que o cliente mandou. Vale para o CPF ditado em áudio; na foto a descrição esconde o CPF, e
  # quem lê o número é o leitor de documento (`cpfs_das_fotos`).
  LEITURAS_DO_ANEXO = Autonomia::Copilot::MidiaDaConversa::CHAVES
  # Conjuntos do String#delete (não são regex).
  FORA_DE_DIGITO = '^0-9'.freeze
  FORA_DA_PLACA = '^A-Z0-9'.freeze

  def initialize(account, contact_inbox)
    @account = account
    @contact_inbox = contact_inbox
  end

  # -> os seguros (relation) de quem escreve: os do CPF confirmado e os da ficha deste número. nil quando não se sabe quem é.
  def seguros
    confirmado = documento
    return da_ficha if confirmado.nil?

    dele = da_conta.where(dono_documento: confirmado)
    da_ficha ? dele.or(da_ficha) : dele
  end

  # -> o CPF confirmado, na forma de comparação, ou nil.
  def documento
    guardada = confirmacao
    return if guardada&.documento.nil?

    ultima_vez = guardada.usada_em.to_date
    return if ultima_vez < comeco_da_conversa(ultima_vez)

    guardada.update!(usada_em: Time.current)
    guardada.documento
  end

  # Errou demais há pouco: não adianta pedir os dados.
  def bloqueado?
    guardada = confirmacao
    guardada.present? && erros_recentes(guardada) >= ERROS_MAXIMOS
  end

  # -> :confirmado, :empresa, :cpf_invalido, :cpf_nao_escrito, :falta_dado, :dado_invalido, :nao_bateu ou
  # :muitas_tentativas. O documento que já vale para o número não pede o segundo dado. nascimento: AAAA-MM-DD.
  def confirmar(cpf:, nascimento: nil, placa: nil)
    numero = Relacionamentos::NumeroDeDocumento.new(cpf)
    return :cpf_invalido unless numero.valido?
    return :confirmado if conhecido?(numero.canonico)
    return :empresa unless numero.tipo == Relacionamentos::NumeroDeDocumento::CPF
    return :cpf_nao_escrito unless dito?(numero.canonico)

    com_o_segundo_dado(numero.canonico, nascimento.to_s.strip, self.class.placa(placa))
  end

  # O segundo dado chegou sem o CPF: serve o CPF que este número já mandou, se é o do seguro com esse dado. -> :confirmado,
  # :falta_cpf ou :muitas_tentativas. Não bater aqui não é erro do cliente: não conta.
  def confirmar_com_o_que_ja_disse(nascimento: nil, placa: nil)
    dados = segundo_dado(nascimento.to_s.strip, self.class.placa(placa))
    return :falta_cpf if dados.empty?
    return :muitas_tentativas if bloqueado?

    documento = candidatos(dados[:placa]).find { |candidato| bate?(candidato, dados) && dito?(candidato) }
    documento ? conferir(documento, dados) : :falta_cpf
  end

  def self.placa(texto) = texto.to_s.upcase.delete(FORA_DA_PLACA)

  private

  def da_conta = Carteira::Apolice.where(account_id: @account.id)

  # Só com seguro do último ano: a ficha que só tem os antigos não responde nada, e o CPF pode achar o de agora.
  def da_ficha
    return @da_ficha if defined?(@da_ficha)

    dela = da_conta.where(contact_id: @contact_inbox.contact_id, fim_vigencia: Carteira::SegurosParaOAgente.desde(@account)..)
    @da_ficha = (dela if telefone_da_ficha? && dela.exists?)
  end

  # Com e sem o nono dígito, como o WhatsApp manda o número brasileiro.
  def telefone_da_ficha?
    telefone = @contact_inbox.contact&.phone_number
    telefone.present? && Crm::BookingV2::PhoneLookup.candidates("+#{@contact_inbox.source_id}").include?(telefone)
  end

  def conhecido?(numero)
    return true if numero == documento
    return false if da_ficha.nil?

    tipo = Relacionamentos::NumeroDeDocumento.guardado(numero).tipo
    da_ficha.pluck(:dono_documento).include?(numero) ||
      Relacionamentos::Documentos.new(@account).ler(@contact_inbox.contact, tipo: tipo)&.valor == numero
  end

  # Os CPFs que podem ser o dele: os dos seguros com esta placa e os das fotos.
  def candidatos(placa)
    da_placa = placa ? da_conta.where(placa: placa).where.not(dono_documento: nil).pluck(:dono_documento) : []
    (da_placa + cpfs_das_fotos).uniq.select { |numero| Relacionamentos::NumeroDeDocumento.guardado(numero).cpf? }
  end

  def confirmacao
    Carteira::Confirmacao.find_by(contact_inbox_id: @contact_inbox.id)
  end

  def com_o_segundo_dado(documento, nascimento, placa)
    return :falta_dado if nascimento.empty? && placa.empty?

    dados = segundo_dado(nascimento, placa)
    dados.empty? ? :dado_invalido : conferir(documento, dados)
  end

  def segundo_dado(nascimento, placa)
    dados = {}
    dados[:segurado_nascimento] = nascimento if Carteira::DadosDoSegurado.nascimento?(nascimento)
    dados[:placa] = placa if Carteira::DadosDoSegurado.placa?(placa)
    dados
  end

  # Sob a trava da linha, para duas tentativas ao mesmo tempo contarem as duas.
  def conferir(documento, dados)
    guardada = Carteira::Confirmacao.create_or_find_by!(contact_inbox_id: @contact_inbox.id) { |nova| nova.account_id = @account.id }
    guardada.with_lock do
      recentes = erros_recentes(guardada)
      next :muitas_tentativas if recentes >= ERROS_MAXIMOS
      next errou(guardada, recentes) unless bate?(documento, dados)

      agora = Time.current
      guardada.update!(documento: documento, confirmada_em: agora, usada_em: agora, erros: 0, errou_em: nil)
      :confirmado
    end
  end

  def bate?(documento, dados)
    da_conta.where(dono_documento: documento).any? { |apolice| dados.any? { |coluna, valor| apolice[coluna] == valor } }
  end

  def erros_recentes(guardada)
    guardada.errou_em && guardada.errou_em > JANELA_DOS_ERROS.ago ? guardada.erros : 0
  end

  def errou(guardada, recentes)
    guardada.update!(erros: recentes + 1, errou_em: recentes.zero? ? Time.current : guardada.errou_em)
    :nao_bateu
  end

  def dito?(documento)
    mensagens_lidas.any? { |mensagem| textos_da(mensagem).any? { |texto| texto.to_s.delete(FORA_DE_DIGITO).include?(documento) } } ||
      cpfs_das_fotos.include?(documento)
  end

  def mensagens_lidas
    @mensagens_lidas ||= mensagens_do_cliente.where('messages.created_at >= ?', comeco_da_conversa.in_time_zone('UTC'))
                                             .reorder(id: :desc).limit(MENSAGENS_LIDAS).includes(:attachments).to_a
  end

  # O CPF dos documentos fotografados (CNH, RG, CPF). O que não deu para ler não traz nada, e o agente pede o CPF escrito.
  def cpfs_das_fotos
    @cpfs_das_fotos ||= documentos_das_fotos.flat_map { |lido| Array(lido['campos']) }
                                            .filter_map { |campo| campo['valor'] if campo['nome'] == 'cpf' }
  end

  def documentos_das_fotos
    return [] unless Crm::Ai::LeitorDeMidia.ligada?(@account)

    leitor = Crm::Ai::LeitorDeDocumento.new(account: @account)
    ate_em = PRAZO_DAS_FOTOS.from_now
    fotos = mensagens_lidas.flat_map(&:attachments).select { |anexo| %w[image file].include?(anexo.file_type.to_s) }
    fotos.first(FOTOS_LIDAS).filter_map do |foto|
      resta = (ate_em - Time.current).floor
      leitor.ler(foto, prazo: [resta, Crm::Ai::LeitorDeDocumento::PRAZO].min) if resta.positive?
    end
  end

  def textos_da(mensagem)
    [mensagem.content, *mensagem.attachments.flat_map { |anexo| anexo.meta.to_h.values_at(*LEITURAS_DO_ANEXO) }]
  end

  # O primeiro dia da conversa de agora: o que veio depois do último intervalo maior que SEM_CONVERSA entre dois dias com
  # mensagem do cliente (`dias`: outros dias em que se sabe que ele estava aqui). Os dias são em UTC, como no banco.
  def comeco_da_conversa(*dias)
    dias = (dias_com_mensagem + dias + [Time.now.utc.to_date]).uniq.sort
    dias.each_cons(2).reverse_each.find { |antes, depois| depois - antes > SEM_CONVERSA.in_days }&.last || dias.first
  end

  def dias_com_mensagem
    @dias_com_mensagem ||= mensagens_do_cliente.reorder(nil).distinct.pluck(Arel.sql('DATE(messages.created_at)'))
  end

  def mensagens_do_cliente
    Message.incoming.joins(:conversation).where(account_id: @account.id, conversations: { contact_inbox_id: @contact_inbox.id })
  end
end
