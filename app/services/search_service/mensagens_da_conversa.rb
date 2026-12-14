# #3408 — a lupa da conversa aberta, como no WhatsApp Web: as mensagens desta conversa que têm todas as palavras, no
# texto, no áudio transcrito ou no que se falou numa ligação (#3637), sem diferença de acento (SearchService::SemAcento,
# a mesma expressão dos índices trigram).
# Da mais recente para a mais antiga, POR_PAGINA de cada vez; `antes_de` (o id da última que a tela recebeu) pede as
# mais antigas que ela. Mesmas regras de palavra da busca da lista: até MAXIMO_DE_PALAVRAS, cada uma com 3 letras ou
# mais. Sem limite de data: a conversa inteira.
class SearchService::MensagensDaConversa
  POR_PAGINA = 20
  TIPOS = SearchService::MensagensDaLista::TIPOS
  TRANSCRICAO = SearchService::MensagensDaLista::TRANSCRICAO
  MAXIMO_DE_CARACTERES = SearchService::BuscaDaLista::MAXIMO_DE_CARACTERES
  MAXIMO_DE_PALAVRAS = SearchService::BuscaDaLista::MAXIMO_DE_PALAVRAS
  MINIMO_DE_LETRAS = SearchService::BuscaDaLista::MINIMO_DE_LETRAS_NA_MENSAGEM
  # Conversa enorme (grupo com centenas de milhares de mensagens) e palavra rara: o teto da busca da lista, para não
  # prender o servidor. Estourou, `pagina` devolve nil e a tela oferece "Tentar de novo".
  TEMPO_MAXIMO = SearchService::BuscaDaLista::TEMPO_MAXIMO
  # Fora do Guia (`Guide::Acoes::FORA_DO_GUIA`): ele já acha mensagem pela busca da lista (`busca_da_lista`), e o
  # catálogo de leitura vai inteiro em toda pergunta, já perto do teto: uma rota a mais empurra a memória dele para fora.
  FORA_DO_GUIA = ['GET conversations/:conversation_id/busca'].freeze
  # #3637: o que se falou na ligação ligada à mensagem (a linha da ligação WAHA, ou a mensagem de voz do Twilio e do
  # WhatsApp oficial). As falas da ligação WAHA (as guardadas e, da agente de IA, as ao vivo) só com o texto de cada
  # fala: a `transcript` dela traz "Cliente:" e "Atendente:" em toda linha, e "cliente" acharia toda ligação. As outras
  # ligações só têm a `transcript`. Fica fora do índice trigram: a busca já está presa a uma conversa só.
  FALAS_DA_LIGACAO = <<~SQL.squish.freeze
    CASE WHEN jsonb_path_exists(calls.meta, '$.falas[*]') OR jsonb_path_exists(calls.meta, '$.falas_ao_vivo[*]')
    THEN concat_ws(' ', jsonb_path_query_array(calls.meta, '$.falas[*].texto')::text,
                   jsonb_path_query_array(calls.meta, '$.falas_ao_vivo[*].texto')::text)
    ELSE calls.transcript END
  SQL

  def initialize(conversa:, texto:, antes_de: nil)
    @conversa = conversa
    # O NUL não cabe num texto do Postgres.
    @palavras = texto.to_s.delete("\u0000")[0, MAXIMO_DE_CARACTERES].split.first(MAXIMO_DE_PALAVRAS)
                     .select { |palavra| palavra.length >= MINIMO_DE_LETRAS }
    @antes_de = antes_de
  end

  # [mensagens, tem_mais], ou nil quando passou do TEMPO_MAXIMO.
  def pagina
    return [[], false] if @palavras.empty?

    achadas = com_tempo_maximo do
      depois_do_cursor(com_as_palavras).includes(*associacoes)
                                       .reorder('messages.created_at DESC, messages.id DESC')
                                       .limit(POR_PAGINA + 1).to_a
    end
    achadas && [achadas.first(POR_PAGINA), achadas.size > POR_PAGINA]
  end

  private

  # Como na busca da lista: o teto vale só aqui dentro; numa transação de fora (savepoint), o teto anterior volta no fim.
  def com_tempo_maximo
    conexao = ActiveRecord::Base.connection
    anterior = conexao.select_value('SHOW statement_timeout')
    ActiveRecord::Base.transaction(requires_new: true) do
      conexao.execute("SET LOCAL statement_timeout = '#{TEMPO_MAXIMO}'")
      linhas = yield
      conexao.execute("SET LOCAL statement_timeout = #{conexao.quote(anterior)}")
      linhas
    end
  rescue ActiveRecord::QueryCanceled
    nil
  end

  def palavras_em(expressao)
    SearchService::SemAcento.todas_as_palavras(expressao, @palavras)
  end

  # A ligação vem junto (#3637) só onde o model dela existe (o overlay `enterprise/`).
  def associacoes
    base = [:attachments, :sender, { conversation: :contact }]
    Message.reflect_on_association(:call) ? [*base, :call] : base
  end

  def com_as_palavras
    base = @conversa.messages.where(message_type: TIPOS)
    no_audio = Attachment.unscoped.where('attachments.message_id = messages.id').where(*palavras_em(TRANSCRICAO))
    condicao, *valores = palavras_em(FALAS_DA_LIGACAO)
    na_ligacao = @conversa.messages.where("EXISTS (SELECT 1 FROM calls WHERE calls.message_id = messages.id AND #{condicao})", *valores)
    base.where(*palavras_em('messages.content')).or(base.where(no_audio.arel.exists)).or(na_ligacao)
  end

  # A ordem é por data e, no empate, pelo id: o cursor compara os dois juntos. Um id que não é desta conversa não vale.
  def depois_do_cursor(achadas)
    cursor = @antes_de.present? && @conversa.messages.find_by(id: @antes_de)
    return achadas unless cursor

    achadas.where('(messages.created_at, messages.id) < (?, ?)', cursor.created_at, cursor.id)
  end
end
