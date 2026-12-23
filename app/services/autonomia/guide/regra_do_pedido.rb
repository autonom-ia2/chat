# A base das regras que decidem pelo corpo do pedido e pelo registro que ele muda (#4085): a mesma ação às vezes tem
# desfazer (renomear o agente) e às vezes não (pôr o agente para atender). Quem herda declara `REGRAS`: a ação e o
# método que responde se, neste pedido, ela não tem volta. `PeloQueFaz` pergunta a cada uma, e o spec das classes cobra
# que toda ação `depende` de lib/operator_guide/classes-das-acoes.yml tenha uma regra.
class Autonomia::Guide::RegraDoPedido
  # O job que manda as mensagens agendadas passa de minuto em minuto: abaixo disto, não dá tempo de desfazer.
  EM_BREVE = 10.minutes

  def self.acoes = self::REGRAS.keys

  # `dados` com o corpo já como a plataforma vai recebê-lo (`PeloQueFaz.sem_volta?` normaliza antes).
  def self.vale?(account, acao, dados)
    regra = self::REGRAS[acao.to_s]
    regra.present? && dados.present? && new(account, acao, dados).public_send(regra) == true
  end

  # PATCH e PUT caem na mesma action.
  def self.ao_editar(recurso, regra) = { "PATCH #{recurso}" => regra, "PUT #{recurso}" => regra }

  def initialize(account, acao, dados)
    @account = account
    @valores = ::Autonomia::Guide::Formatos::Conferencia.new(acao, dados[:corpo], conta: account).valores
    @caminho = (dados[:caminho] || {}).to_h.with_indifferent_access
  end

  private

  attr_reader :account, :valores, :caminho

  def ligado?(valor) = ActiveModel::Type::Boolean.new.cast(valor) == true

  def liga?(campo, registro) = ligado?(valores[campo]) && !registro.public_send(campo)

  # A regra roda antes da conferência do corpo: valor de outro tipo vira nil, e a conferência explica ao Guia o certo.
  def numero(valor) = Integer(valor.to_s, 10, exception: false)

  def horario(quando)
    Time.zone.parse(quando.to_s)
  rescue ArgumentError
    nil
  end

  def em_breve?(quando) = horario(quando).present? && horario(quando) <= EM_BREVE.from_now
end
