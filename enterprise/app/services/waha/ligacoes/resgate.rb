# Quem passou a ligação sumiu (aba fechada, internet caiu) e a passagem falhou com o cliente na música (#3512, regra
# aprovada pelo Rodrigo em 09/12): a ligação toca de novo para quem passou (30 s); depois, para todos os livres da
# caixa, o sugerido da Atribuição primeiro (60 s). Ninguém atendeu: o painel encerra a ligação, e a conversa fica com
# "Escrever para o cliente". Cada rodada é uma passagem no modo direto, com `rodada` preenchida.
class Waha::Ligacoes::Resgate
  include Waha::Ligacoes::GuardaDaPassagem

  RODADAS = { 'quem_passou' => 30.seconds, 'livres' => 60.seconds }.freeze

  def initialize(call:, motor:)
    @call = call
    @motor = motor
  end

  def comecar(anterior, rodada = 'quem_passou')
    para = rodada == 'quem_passou' ? [anterior['de']].compact : livres
    return encerrar if para.empty?

    passagem = @call.with_lock do
      next nil unless @call.in_progress? && !Waha::Ligacoes::Passagem.em_andamento?(@call)

      gravar!(nova(de: nil, de_nome: anterior['de_nome'], para: para, modo: 'direto', rodada: rodada))
    end
    return if passagem.nil?

    aviso.chegou(passagem)
    agendar(passagem, RODADAS.fetch(rodada))
  end

  # A rodada acabou sem ninguém (`id`: a passagem ainda guardada, que sai agora e avisa quem a via tocar).
  def proxima(passagem, id = nil)
    tirar!(id) if id
    return encerrar if passagem['rodada'] == 'livres'

    aviso.para(destinatarios(passagem), 'desfeita', motivo: 'nao_atendeu') if id
    comecar(passagem, 'livres')
  end

  private

  def livres
    Waha::Ligacoes::Colegas.new(call: @call, agent: nil).lista[:livres].pluck(:id)
  end

  def encerrar
    Waha::Ligacoes::Fim.sem_ninguem!(@call, @motor)
  end
end
