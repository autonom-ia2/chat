# O CPF que o cliente falou na ligação (#4147). O reconhecimento pelo CPF só vale com o que veio de quem está do outro lado
# (Carteira::ClienteDoNumero): na conversa por escrito, a mensagem prova isso; na voz, quem entende o número é o modelo, e a
# transcrição nem sempre traz os dígitos.
#
# O modelo lê a memória da ficha inteira, e nela pode haver o CPF de outra pessoa. Por isso o número que ele manda só vale como falado
# quando não está em nada do que ele leu nesta ligação: tudo com que ela começou e o que as ferramentas devolveram (`leu`). O que está lá
# também vale quando a transcrição das falas do cliente traz os dígitos. Sem saber o que ele leu, nada vale.
#
# A fala transcrita pode trazer o número por extenso, que aqui não se reconhece. A deste número não preocupa; na ficha que já ligou de
# outro (`ligou_de_outro_numero?`), ela pode ser de outra pessoa, e só vale a transcrição.
class Autonomia::Agents::Voz::OuvidoNaLigacao
  # Conjunto do String#delete (não é regex).
  FORA_DE_DIGITO = '^0-9'.freeze

  def initialize(call)
    @call = call
    @lido = []
  end

  # As ferramentas rodam em threads da Ponte, às vezes duas ao mesmo tempo: o `<<` não perde o texto de nenhuma, e o `+=` perderia.
  def leu(texto)
    @lido << texto.to_s.delete(FORA_DE_DIGITO)
    texto
  end

  # documento: só os dígitos. Procurado sem os zeros da frente, que uma planilha ou uma nota pode ter perdido.
  def falou?(documento)
    return false if @lido.empty?

    sem_zeros = documento.to_i.to_s
    novo = @lido.none? { |digitos| digitos.include?(sem_zeros) } && !ligou_de_outro_numero?
    novo || transcrito?(documento)
  end

  private

  def ligou_de_outro_numero?
    return false if @call.nil?

    @call.class.joins(:conversation).where(account_id: @call.account_id, contact_id: @call.conversation.contact_id)
         .where.not(conversations: { contact_inbox_id: @call.conversation.contact_inbox_id }).exists?
  end

  # As falas são gravadas de outro lugar enquanto a ligação corre (Waha::Ligacoes::Ia::Ligacao::FalasAoVivo): lidas do banco a cada vez.
  def transcrito?(documento)
    return false if @call.nil?

    falas = Array(@call.class.where(id: @call.id).pick(:meta).to_h[Waha::Ligacoes::Ia::Ligacao::FALAS])
    falas.select { |fala| fala['lado'] == 'cliente' }.pluck('texto').join.delete(FORA_DE_DIGITO).include?(documento)
  end
end
