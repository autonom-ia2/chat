# Quem é o cliente que escreve deste número (Carteira::NumeroDaConversa), para o agente responder sobre os seguros dele (#4030,
# #4066). Há dois jeitos:
#
# 1. PELA FICHA (Carteira::FichaDoNumero; decisão do Rodrigo em 23/12/2026, com o risco do telefone cadastrado errado): o número é o
#    telefone da ficha em que a corretora guardou os seguros. Ele não prova nada: os seguros dessa ficha são dele, e os da
#    empresa também, quando é ela a pessoa do seguro. Trabalhar na empresa não basta: o vínculo da ficha com a empresa também
#    nasce sozinho, do e-mail que a pessoa diz na conversa. O número que entrou na ficha por junção não vale: tem de ser o
#    telefone dela. As fichas que pedem o CPF assim mesmo estão lá.
# 2. PELO CPF: ele diz o CPF e mais um dado, a data de nascimento ou a placa. Batendo os dois com um seguro da conta, o número
#    fica reconhecido (Carteira::Confirmacao).
#
# - A confirmação vale para o número, não para a ficha, e deixa de valer depois de SEM_CONVERSA sem mensagem dele: o número
#   pode ter mudado de dono.
# - O CPF tem de ter vindo deste número (`dito?`), escrito, ditado em áudio ou em foto de documento, desde o último intervalo
#   maior que SEM_CONVERSA, ou falado na ligação de agora (Autonomia::Agents::Voz::OuvidoNaLigacao). O modelo lê o histórico da
#   ficha inteira, e o CPF que está lá pode ser de outra pessoa. No WhatsApp por QR Code o recorte é menor (`desde_quando`).
# - Depois de ERROS_MAXIMOS tentativas que não batem, recusa sem conferir até passar ESPERA_DOS_ERROS desde a última. O que
#   está fora da forma é erro de digitação: não conta.
# - `:nao_bateu` é uma resposta só: o CPF sem seguro, o seguro sem o segundo dado e o dado errado. Quem pergunta não fica
#   sabendo se existe seguro com aquele CPF.
# - Só CPF. O CNPJ e a placa de uma empresa são públicos, e não provam que a pessoa fala por ela: fora da ficha, a equipe
#   responde.
#
# No Instagram, no Messenger, no site e no e-mail não há número (Carteira::PessoaDoCanal; #4147): só o jeito 2 vale, os erros contam também
# por CPF, em todas as conversas da conta (Carteira::ErrosDoCpf), e no site a confirmação dura um dia, só naquela conversa.
#
# Nenhum número vai para log.
class Carteira::ClienteDoNumero
  SEM_CONVERSA = 365.days
  DITO_HA_POUCO = 1.day
  ERROS_MAXIMOS = 5
  ESPERA_DOS_ERROS = 1.hour
  MENSAGENS_LIDAS = 200
  CPFS_NA_CONVERSA = 3
  # O que a plataforma já leu do que o cliente mandou. Vale para o CPF ditado em áudio; na foto a descrição esconde o CPF, e
  # quem lê o número é o leitor de documento (`cpfs_das_fotos`).
  LEITURAS_DO_ANEXO = Autonomia::Copilot::MidiaDaConversa::CHAVES
  # Conjuntos do String#delete (não são regex).
  FORA_DE_DIGITO = '^0-9'.freeze
  FORA_DA_PLACA = '^A-Z0-9'.freeze

  # -> nil quando não dá para saber de que número é a conversa. delivery: o turno do agente; sem ele, só a conferência de quem é.
  def self.da_conversa(conversation, delivery = nil)
    numero = Carteira::NumeroDaConversa.da(conversation, ligacao: delivery&.ligacao)
    return if numero.nil?

    delivery&.seguro_para!
    new(conversation.account, conversation.contact_inbox, numero: numero, ouvido: delivery&.ouvido)
  end

  # numero: Carteira::NumeroDaConversa ou Carteira::PessoaDoCanal; sem ele, o do vínculo (WhatsApp oficial).
  # ouvido: na ligação, o que o cliente falou nela.
  def initialize(account, contact_inbox, numero: Carteira::NumeroDaConversa.do_vinculo(contact_inbox), ouvido: nil)
    @account = account
    @contact_inbox = contact_inbox
    @numero = numero
    @ouvido = ouvido
    @erros_do_cpf = Carteira::ErrosDoCpf.new(account, conta: numero.erros_por_cpf?)
    @ficha = Carteira::FichaDoNumero.new(account, contact_inbox, numero)
  end

  delegate :atencao, to: :@ficha

  # Sem a data da consulta guardada o seguro não sai, e quem responde é a equipe.
  def so_com_a_equipe? = @guardou == false || @ficha.so_com_a_equipe?

  # -> os seguros (relation) de quem escreve: os do CPF confirmado e os da ficha deste número. nil quando não se sabe quem é.
  def seguros = os_dele&.then { |todos| todos if !todos.exists? || (@guardou = Carteira::Confirmacao.mostrou?(@contact_inbox, @account)) }

  # O seguro é de quem está neste número? Só confere: quem perguntou está noutra conversa, e isso não renova a confirmação daqui
  # (SegurosDoCliente::EntregaDaApolice.onde).
  def dono_de?(apolice) = os_dele(a_que_vale&.documento)&.exists?(id: apolice.id) || false

  # -> o CPF confirmado, na forma de comparação, ou nil.
  def documento
    a_que_vale&.then do |guardada|
      guardada.update!(usada_em: Time.current)
      guardada.documento
    end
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
    return :confirmado if numero.canonico == documento
    return com_a_ficha(numero, nascimento, placa) if da_ficha && da_ficha_dele?(numero)
    return :empresa unless numero.tipo == Relacionamentos::NumeroDeDocumento::CPF
    return :cpf_nao_escrito unless dito?(numero.canonico)

    com_o_segundo_dado(numero.canonico, nascimento.to_s.strip, self.class.placa(placa))
  end

  # O segundo dado chegou sem o CPF: serve o CPF que este número já mandou, se é o do seguro com esse dado. -> :confirmado,
  # :falta_cpf, :nao_bateu ou :muitas_tentativas. Com um CPF na conversa, não bater conta como erro, como em `confirmar`.
  def confirmar_com_o_que_ja_disse(nascimento: nil, placa: nil)
    dados = segundo_dado(nascimento.to_s.strip, self.class.placa(placa))
    return :falta_cpf if dados.empty?
    return :muitas_tentativas if bloqueado?

    batem = os_que_batem(dados)
    return conferir(batem.first, dados) if batem.one?

    ditos = cpfs_escritos | Array(@cpfs_das_fotos)
    return :falta_cpf if batem.any? || ditos.empty?

    @erros_do_cpf.nao_bateram(ditos)
    na_confirmacao { |guardada| errou(guardada) }
  end

  # A conta tem algum seguro atual. Sem nenhum, pedir o CPF não leva a nada, e o agente nem recebe a consulta
  # (Native::SegurosDoCliente). O seguro sem CPF também conta: a placa dele acha o telefone do guincho (AssistenciaPelaPlaca).
  def self.alguem_na_carteira?(account)
    Carteira::Apolice.exists?(account_id: account.id, fim_vigencia: Carteira::SegurosParaOAgente.desde(account)..)
  end

  def self.placa(texto) = texto.to_s.upcase.delete(FORA_DA_PLACA)

  private

  def os_dele(confirmado = documento)
    dele = da_conta.where(dono_documento: confirmado) if confirmado
    dele && da_ficha ? dele.or(da_ficha) : dele || da_ficha
  end

  def da_conta = Carteira::Apolice.where(account_id: @account.id)

  # Os da ficha deste número, ou nil.
  def da_ficha = @ficha.seguros

  # Com um seguro sem dono guardado (o da planilha) não há com o que comparar: o número da ficha basta.
  def da_ficha_dele?(numero)
    donos = da_ficha.pluck(:dono_documento)
    donos.include?(nil) || donos.include?(numero.canonico) ||
      Relacionamentos::Documentos.new(@account).ler(@contact_inbox.contact, tipo: numero.tipo)&.valor == numero.canonico
  end

  # A ficha já basta, e por isso a resposta é sempre :confirmado. Com o CPF e o outro dado certos, a confirmação também fica
  # guardada: ela traz os seguros dele que estão noutra ficha. A conferência conta os erros como a de qualquer número.
  def com_a_ficha(numero, nascimento, placa)
    dados = segundo_dado(nascimento.to_s.strip, self.class.placa(placa))
    conferir(numero.canonico, dados) if numero.cpf? && dados.any? && dito?(numero.canonico)
    :confirmado
  end

  # Os CPFs que este número já mandou e que batem com o segundo dado. As fotos só são lidas quando podem resolver: quem pediu
  # guincho manda a foto da batida e a placa, e não pode esperar por elas à toa. Quando dois batem, ele tem de dizer qual é o dele.
  def os_que_batem(dados)
    escritos = @erros_do_cpf.livres(cpfs_escritos)
    batem = da_conta.where(dono_documento: escritos).distinct.pluck(:dono_documento).select { |numero| bate?(numero, dados) }
    return batem if batem.any? || !vale_ler_foto?(dados)

    @erros_do_cpf.livres(cpfs_das_fotos.uniq).select { |numero| cpf?(numero) && bate?(numero, dados) }
  end

  def vale_ler_foto?(dados)
    dados.key?(:segurado_nascimento) || da_conta.exists?(placa: dados[:placa])
  end

  # Todo CPF que confere nos dígitos do que o cliente mandou. O número por acaso cai no dígito verificador ou não é de seguro.
  # Com mais de CPFS_NA_CONVERSA não dá para saber qual é o dele: vazio, e ele diz qual é.
  def cpfs_escritos
    @cpfs_escritos ||= begin
      todos = mensagens_lidas.flat_map { |mensagem| textos_da(mensagem) }.flat_map { |texto| cpfs_em(texto.to_s) }.uniq
      todos.size > CPFS_NA_CONVERSA ? [] : todos
    end
  end

  def cpfs_em(texto)
    digitos = texto.delete(FORA_DE_DIGITO).chars
    digitos.each_cons(Relacionamentos::NumeroDeDocumento::TAMANHO_DO_CPF).map(&:join)
           .select { |numero| Relacionamentos::NumeroDeDocumento.guardado(numero).valido? }
  end

  def cpf?(numero) = Relacionamentos::NumeroDeDocumento.guardado(numero).cpf?

  def confirmacao
    Carteira::Confirmacao.find_by(contact_inbox_id: @contact_inbox.id)
  end

  # A confirmação de um CPF, se ainda vale para este número.
  def a_que_vale
    guardada = confirmacao
    return if guardada&.documento.nil? || guardada.numero != @numero.chave || @numero.venceu?(guardada.confirmada_em)

    ultima_vez = guardada.usada_em.to_date
    guardada unless ultima_vez < comeco_da_conversa(ultima_vez)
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
  def na_confirmacao
    guardada = Carteira::Confirmacao.create_or_find_by!(contact_inbox_id: @contact_inbox.id) { |nova| nova.account_id = @account.id }
    guardada.with_lock { yield guardada }
  end

  def conferir(documento, dados)
    Carteira::Confirmacao.outra_pessoa!(@contact_inbox, documento) if bate?(documento, dados)
    na_confirmacao do |guardada|
      next :muitas_tentativas if erros_recentes(guardada) >= ERROS_MAXIMOS
      # O CPF que já errou demais responde como o que não bate (Carteira::ErrosDoCpf).
      next errou(guardada) unless @erros_do_cpf.tentar?(documento) && bate?(documento, dados)

      @erros_do_cpf.bateu(documento)
      agora = Time.current
      # Os erros ficam: vencem pela espera. Zerados aqui, quem sabe dois CPFs certos tentaria um terceiro sem fim.
      guardada.update!(documento: documento, numero: @numero.chave, confirmada_em: agora, usada_em: agora)
      :confirmado
    end
  end

  def bate?(documento, dados)
    da_conta.where(dono_documento: documento).any? { |apolice| dados.any? { |coluna, valor| apolice[coluna] == valor } }
  end

  def erros_recentes(guardada)
    guardada.errou_em && guardada.errou_em > ESPERA_DOS_ERROS.ago ? guardada.erros : 0
  end

  def errou(guardada)
    guardada.update!(erros: erros_recentes(guardada) + 1, errou_em: Time.current)
    :nao_bateu
  end

  def dito?(documento) = escrito?(documento) || @ouvido&.falou?(documento) || cpfs_das_fotos.include?(documento)

  def escrito?(documento)
    mensagens_lidas.any? { |mensagem| textos_da(mensagem).any? { |texto| texto.to_s.delete(FORA_DE_DIGITO).include?(documento) } }
  end

  def mensagens_lidas
    @mensagens_lidas ||= mensagens_do_cliente.where('messages.created_at >= ?', desde_quando)
                                             .reorder(id: :desc).limit(MENSAGENS_LIDAS).includes(:attachments)
                                             .select { |mensagem| @numero.disse?(mensagem) }
  end

  # Desde quando o que foi dito é deste número. No WhatsApp por QR Code a corretora troca o telefone da ficha e a conversa segue no
  # mesmo vínculo, sem a mensagem dizer de que número veio: vale o que veio depois da troca. Sem troca marcada, ela pode ter sido
  # antes de a marca existir (#4147): vale o de há pouco.
  def desde_quando
    comeco = comeco_da_conversa.in_time_zone('UTC')
    @numero.chave ? [comeco, @numero.desde || DITO_HA_POUCO.ago].max : comeco
  end

  # O CPF dos documentos fotografados (CNH, RG, CPF). O que não deu para ler não traz nada, e o agente pede o CPF escrito.
  def cpfs_das_fotos
    @cpfs_das_fotos ||= Carteira::CpfNasFotos.new(@account, mensagens_lidas).call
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
