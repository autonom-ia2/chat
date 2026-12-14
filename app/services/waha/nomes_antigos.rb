# #3330 — conserto dos contatos que já nasceram com o código interno do WhatsApp no nome. Roda pela tarefa
# `waha:nomes_dos_contatos` (lib/tasks/waha_nomes_dos_contatos.rake), uma conta por vez, em lotes pequenos. Sem `gravar`,
# só diz o que faria.
#
# - Entra só o contato cujo nome é IGUAL a um dos códigos que o conector guardou nele mesmo. Nome escrito por pessoa nunca
#   é igual, e a igualdade é conferida de novo na hora de gravar, com o contato travado.
# - O nome novo segue a regra de sempre (Waha::NomeAutomatico): agenda, perfil, telefone formatado.
# - O nome anterior fica em `additional_attributes['waha_nome_anterior']`, para o `desfazer`. O desfazer só devolve o nome
#   de quem ainda está com o que esta tarefa pôs; trocado depois, por pessoa ou pelo WhatsApp, fica como está.
# - Entre um contato e outro há uma pausa: cada um faz uma consulta ao motor e dispara o `contact_updated` da conta
#   (automações e webhooks). A sessão que falha MAX_FALHAS vezes seguidas sai desta rodada; os contatos dela são pulados,
#   não gastam o lote e continuam com o nome antigo para a próxima.
class Waha::NomesAntigos
  ANTERIOR = 'waha_nome_anterior'.freeze
  MAX_FALHAS = 3
  LOTE = 50
  PAUSA = 2
  CODIGO_NO_NOME = <<~SQL.squish.freeze
    contacts.name IN (contacts.custom_attributes ->> 'waha_whatsapp_chat_id',
                      contacts.custom_attributes ->> 'waha_whatsapp_jid',
                      contacts.custom_attributes ->> 'waha_whatsapp_lid')
    AND (contacts.name LIKE '%@c.us' OR contacts.name LIKE '%@s.whatsapp.net' OR contacts.name LIKE '%@lid')
  SQL
  # Contam no lote: o que foi gravado ou, na prévia, o que seria.
  DO_LOTE = %i[trocar trocado devolver devolvido].freeze

  # Uma linha do relatório: só o id do contato, o que aconteceu e o motivo (de onde veio o nome, ou por que não). Nunca o
  # nome nem o telefone: o log de produção pode ser público.
  Linha = Struct.new(:contact_id, :situacao, :motivo)

  def initialize(account:, gravar: false, lote: LOTE, pausa: PAUSA)
    @account = account
    @gravar = gravar
    @lote = lote
    @pausa = pausa
    @falhas = Hash.new(0)
  end

  def pendentes
    @account.contacts.where(CODIGO_NO_NOME)
  end

  def trocados
    @account.contacts.where('contacts.additional_attributes -> ? IS NOT NULL', ANTERIOR)
  end

  # O bloco recebe cada linha assim que o contato termina: se a rodada cair no meio, o que já foi feito está no relatório.
  def corrigir(&relatar)
    percorrer(pendentes, relatar) { |contato| corrigir_contato(contato) }
  end

  def desfazer(&relatar)
    percorrer(trocados, relatar) { |contato| desfazer_contato(contato) }
  end

  private

  def percorrer(contatos, relatar)
    linhas = []
    feitos = 0
    contatos.find_each do |contato|
      break if feitos >= @lote

      linhas << sem_parar_os_outros(contato) { yield contato }
      relatar&.call(linhas.last)
      next unless DO_LOTE.include?(linhas.last.situacao)

      feitos += 1
      sleep(@pausa)
    end
    linhas
  end

  # Um contato que não grava (outro campo dele inválido, ou apagado no meio do caminho) não para os outros.
  def sem_parar_os_outros(contato)
    yield
  rescue ActiveRecord::RecordInvalid, ActiveRecord::RecordNotFound => e
    Linha.new(contato.id, :pulado, e.class.name)
  end

  def corrigir_contato(contato)
    caixa = caixa_de(contato)
    return Linha.new(contato.id, :pulado, :sessao_fora) if caixa && @falhas[caixa.id] >= MAX_FALHAS

    escolha = escolher(contato, caixa)
    return Linha.new(contato.id, :pulado, :motor_sem_resposta) if escolha.nil?
    return Linha.new(contato.id, :trocar, escolha.origem) unless @gravar

    trocar(contato, contato.name, escolha)
  end

  # Contato cuja caixa WAHA não existe mais: só o telefone formatado, sem perguntar a ninguém.
  def escolher(contato, caixa)
    return Waha::NomeAutomatico.escolher(contato) if caixa.nil?

    escolha = Waha::NomeDoContato.new(contact: contato, inbox: caixa).escolha
    @falhas[caixa.id] = 0
    escolha
  rescue Waha::NomeDoContato::SemResposta
    @falhas[caixa.id] += 1
    nil
  end

  def caixa_de(contato)
    contato.inboxes.where(channel_type: 'Channel::Api').includes(:channel)
           .find { |caixa| caixa.channel.waha_provider? && caixa.channel.additional_attributes['session'].present? }
  end

  def trocar(contato, codigo, escolha)
    contato.with_lock do
      next Linha.new(contato.id, :mantido, :nome_mudou) unless contato.name == codigo

      registro = { 'nome' => codigo, 'novo' => escolha.nome, 'em' => Time.current.iso8601 }
      contato.update!(name: escolha.nome, additional_attributes: contato.additional_attributes.to_h.merge(ANTERIOR => registro))
      Linha.new(contato.id, :trocado, escolha.origem)
    end
  end

  def desfazer_contato(contato)
    return devolver(contato) unless @gravar

    contato.with_lock { devolver(contato) }
  end

  def devolver(contato)
    registro = contato.additional_attributes.to_h[ANTERIOR].to_h
    return Linha.new(contato.id, :mantido, :nome_mudou) unless registro['novo'].present? && contato.name == registro['novo']
    return Linha.new(contato.id, :devolver, :nome_anterior) unless @gravar

    contato.update!(name: registro['nome'], additional_attributes: contato.additional_attributes.except(ANTERIOR))
    Linha.new(contato.id, :devolvido, :nome_anterior)
  end
end
