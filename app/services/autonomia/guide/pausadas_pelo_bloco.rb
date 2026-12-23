# Ajustar um bloco pelo Guia pausa as automações que outra pessoa ligou e que usam esse bloco (Definicao#salvar_versao!).
# O Desfazer religa cada uma, no nome de quem a ligou, quando tudo está como estava antes da pausa (#4085): o bloco voltou
# à versão de antes, ninguém mexeu na automação, e os outros blocos que ela usa são os mesmos. Senão ela rodaria, com os
# direitos de quem a ligou, algo que essa pessoa não viu; aí fica pausada, e o cartão mostra o caminho para ligar.
#
# O desfazer anda de trás para frente e a pausa vem depois do bloco: na vez dela se confere só a própria automação, e a
# decisão espera o bloco voltar.
class Autonomia::Guide::PausadasPeloBloco
  AUTOMACAO = 'Autonomia::Automacao::Definicao'.freeze
  MOTIVO = 'ficou_pausada'.freeze

  def initialize(mudancas)
    @mudancas = mudancas.select { |mudanca| mudanca.record_type == AUTOMACAO && mudanca.operacao == 'update' }
    @guardadas = []
  end

  # Verdadeiro quando a mudança é uma pausa dessas: quem desfaz a deixa para o `resolver`.
  def guardar?(mudanca)
    bloco = bloco_que_pausou(mudanca)
    automacao = bloco && ::Autonomia::Automacao::Definicao.find_by(id: mudanca.record_id)
    return false if automacao.nil? || automacao.ativa

    @guardadas << [mudanca, bloco, automacao.updated_at == hora(mudanca.depois['updated_at'])]
    true
  end

  # Depois que o resto voltou: entrega cada pausa, e o nome da automação quando ela continua pausada.
  def resolver
    @guardadas.each do |mudanca, bloco, intacta|
      automacao = ::Autonomia::Automacao::Definicao.find(mudanca.record_id)
      religou = intacta && voltou?(bloco) && automacao.religar_como_antes!(mudanca.created_at)
      yield mudanca, (automacao.nome unless religou)
    end
  end

  private

  # A ação que salva um bloco muda a versão dele e só o `ativa` das outras automações.
  def bloco_que_pausou(mudanca)
    return unless @mudancas.include?(mudanca) && so_pausou?(mudanca)

    @mudancas.find { |outra| outra.passo == mudanca.passo && outra.record_id != mudanca.record_id && outra.antes.key?('versao_ativa_id') }
  end

  def so_pausou?(mudanca)
    mudanca.antes['ativa'] == true && mudanca.depois['ativa'] == false && !mudanca.antes.key?('versao_ativa_id')
  end

  def voltou?(bloco)
    ::Autonomia::Automacao::Definicao.exists?(id: bloco.record_id, versao_ativa_id: bloco.antes['versao_ativa_id'])
  end

  # O caderno guarda a hora como o Postgres a escreve, em UTC e sem fuso.
  def hora(texto) = texto && ActiveSupport::TimeZone['UTC'].parse(texto)
end
