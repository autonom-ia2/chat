# Relê no banco o que o Guia acabou de gravar em `custom_attributes` e `additional_attributes` (#4082).
#
# A API responde 200 para qualquer chave, e a resposta que o modelo recebe é cortada: ele dizia "salvei" sem ter visto o
# valor. Aqui ele recebe o que ficou no registro, e o que ficou onde nenhuma tela mostra.
class Autonomia::Guide::ReleituraDaFicha
  MAX_VALOR = 80

  def initialize(acao, conta, caminho:, resposta:)
    @acao = acao.to_s
    @conta = conta
    @caminho = caminho.to_h.stringify_keys
    @resposta = resposta
    @chaves = ::Autonomia::Guide::Formatos::ChavesDaFicha.new(@acao, conta)
  end

  # Para o modelo, nunca para a tela. Nil quando a ação não mexeu nesses campos.
  def texto(valores)
    enviados = enviados(valores)
    return if enviados.empty? || gravado.nil?

    perdidos, ficaram = enviados.partition { |onde, chave, valor| valor.present? && gravado[onde].to_h[chave].blank? }
    [lido(ficaram), nao_ficou(perdidos), sem_tela(ficaram)].compact.join(' ')
  rescue StandardError => e
    # A ação já aconteceu: a releitura que falha não pode virar "não foi feito".
    Rails.logger.error("[autonomia][guide][releitura] account=#{@conta.id} acao=#{@acao} #{e.class}: #{e.message}")
    nil
  end

  private

  def enviados(valores)
    @chaves.livres.flat_map { |onde| valores[onde].is_a?(Hash) ? valores[onde].map { |chave, valor| [onde, chave, valor] } : [] }
  end

  def gravado
    return @gravado if defined?(@gravado)

    id = @acao.include?('/:id') ? @caminho['id'] : criado
    @gravado = id.present? ? modelo.where(account_id: @conta.id).find_by(coluna => id) : nil
  end

  # O id do que acabou de nascer. Criar contato devolve { contact: {...}, contact_inbox: {...} }: o registro é o de dentro.
  # A rota com o id de outro registro (o contato de um card) devolve esse outro, e aí não há o que reler.
  def criado
    return if @acao.include?(':')

    dados = JSON.parse(@resposta.corpo.to_s)
    dados = [dados['payload'], dados].find { |parte| parte.is_a?(Hash) }
    dados = dados['contact'] if modelo == ::Contact && dados['contact'].is_a?(Hash)
    dados['id']
  end

  def modelo = ::Autonomia::Guide::Formatos.para(@acao)['modelo'].constantize

  # A rota da conversa leva o número que a pessoa vê.
  def coluna = modelo == ::Conversation ? :display_id : :id

  def lido(campos)
    return if campos.empty?

    lista = campos.map { |onde, chave, _valor| "#{onde}.#{chave} = #{gravado[onde].to_h[chave].to_json.truncate(MAX_VALOR)}" }
    "Reli o registro e está gravado: #{lista.join('; ')}."
  end

  def nao_ficou(campos)
    "Reli o registro e NÃO ficou gravado: #{nomes(campos)}. Não diga que gravou." if campos.any?
  end

  def sem_tela(campos)
    escondidos = campos.select { |onde, chave, valor| valor.present? && @chaves.fora_da_tela?(onde, chave) }
    return if escondidos.empty?

    "Nenhuma tela mostra #{nomes(escondidos)}: grave a informação numa das chaves que formato_da_acao lista, antes de dizer que salvou."
  end

  def nomes(campos) = campos.map { |onde, chave, _valor| "#{onde}.#{chave}" }.join(', ')
end
