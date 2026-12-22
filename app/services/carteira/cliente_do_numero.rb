# Quem é o cliente que escreve deste número, para o agente responder sobre os seguros dele (#4030; decisão do Rodrigo em
# 22/12/2026: ele se confirma sozinho, na hora). Ele diz o CPF e mais um dado, a data de nascimento ou a placa. Batendo os
# dois com um seguro da conta, o número fica reconhecido (Carteira::Confirmacao).
#
# - Vale para o número, não para a ficha, e deixa de valer depois de SEM_CONVERSA sem mensagem dele: o número pode ter
#   mudado de dono.
# - O CPF tem de ter sido escrito por este número, na conversa de agora (`dito_agora?`). O modelo lê mensagens antigas e o
#   histórico da ficha inteira, e o CPF que está lá pode ser do dono anterior do número ou de outra pessoa da ficha.
# - Depois de ERROS_MAXIMOS tentativas que não batem em JANELA_DOS_ERROS, recusa sem conferir. O que está fora da forma é
#   erro de digitação: não conta.
# - `:nao_bateu` é uma resposta só: o CPF sem seguro, o seguro sem o segundo dado e o dado errado. Quem pergunta não fica
#   sabendo se existe seguro com aquele CPF.
# - Só CPF. O CNPJ e a placa de uma empresa são públicos, e não provam que a pessoa fala por ela: a equipe responde.
#
# Nenhum número vai para log.
class Carteira::ClienteDoNumero
  SEM_CONVERSA = 90.days
  ERROS_MAXIMOS = 3
  JANELA_DOS_ERROS = 24.hours
  MENSAGENS_LIDAS = 200
  # O que a plataforma já leu do que o cliente mandou. Vale para o CPF ditado em áudio; na foto e no arquivo a leitura
  # esconde o CPF antes de guardar, e o agente pede que ele escreva.
  LEITURAS_DO_ANEXO = Autonomia::Copilot::MidiaDaConversa::CHAVES
  # Conjuntos do String#delete (não são regex).
  FORA_DE_DIGITO = '^0-9'.freeze
  FORA_DA_PLACA = '^A-Z0-9'.freeze

  def initialize(account, contact_inbox)
    @account = account
    @contact_inbox = contact_inbox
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
  # :muitas_tentativas. O CPF que já vale para o número não pede o segundo dado de novo. nascimento: AAAA-MM-DD.
  def confirmar(cpf:, nascimento: nil, placa: nil)
    numero = Relacionamentos::NumeroDeDocumento.new(cpf)
    return :cpf_invalido unless numero.valido?
    return :empresa unless numero.tipo == Relacionamentos::NumeroDeDocumento::CPF
    return :confirmado if numero.canonico == documento
    return :cpf_nao_escrito unless dito_agora?(numero.canonico)

    com_o_segundo_dado(numero.canonico, nascimento.to_s.strip, placa.to_s.upcase.delete(FORA_DA_PLACA))
  end

  private

  def confirmacao
    Carteira::Confirmacao.find_by(contact_inbox_id: @contact_inbox.id)
  end

  def com_o_segundo_dado(documento, nascimento, placa)
    return :falta_dado if nascimento.empty? && placa.empty?

    dados = {}
    dados[:segurado_nascimento] = nascimento if Carteira::DadosDoSegurado.nascimento?(nascimento)
    dados[:placa] = placa if Carteira::DadosDoSegurado.placa?(placa)
    dados.empty? ? :dado_invalido : conferir(documento, dados)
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
    Carteira::Apolice.where(account_id: @account.id, dono_documento: documento)
                     .any? { |apolice| dados.any? { |coluna, valor| apolice[coluna] == valor } }
  end

  def erros_recentes(guardada)
    guardada.errou_em && guardada.errou_em > JANELA_DOS_ERROS.ago ? guardada.erros : 0
  end

  def errou(guardada, recentes)
    guardada.update!(erros: recentes + 1, errou_em: recentes.zero? ? Time.current : guardada.errou_em)
    :nao_bateu
  end

  def dito_agora?(documento)
    desde = comeco_da_conversa.in_time_zone('UTC')
    mensagens_do_cliente.where('messages.created_at >= ?', desde).reorder(id: :desc).limit(MENSAGENS_LIDAS).includes(:attachments)
                        .any? { |mensagem| textos_da(mensagem).any? { |texto| texto.to_s.delete(FORA_DE_DIGITO).include?(documento) } }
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
