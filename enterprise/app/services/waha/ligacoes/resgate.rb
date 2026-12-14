# A passagem da ligação (#3512) acabou sem a troca, com o cliente na música: ele volta para quem passou. Se quem passou
# sumiu (aba fechada, internet caiu; o motor sem `audioAttached: true` por mais de 5 s, contrato v1.1), a regra
# aprovada pelo Rodrigo em 09/12: a ligação toca de novo para quem passou (30 s); depois, para todos os livres da caixa,
# o sugerido da Atribuição primeiro (60 s). Ninguém atendeu: o painel encerra a ligação, e a conversa fica com
# "Escrever para o cliente". Cada rodada é uma passagem no modo direto, com `rodada` preenchida; quem atende e não
# conecta (ou sai) devolve a rodada aos outros pelo tempo que falta.
class Waha::Ligacoes::Resgate
  include Waha::Ligacoes::GuardaDaPassagem

  RODADAS = { 'quem_passou' => 30.seconds, 'livres' => 60.seconds }.freeze
  TOLERANCIA = 5.seconds

  def initialize(call:, motor:)
    @call = call
    @motor = motor
  end

  # Fora do resgate: quem passou está no áudio, o cliente volta para ele; senão, a passagem fica em "conferindo" (com
  # o cliente na música e ninguém vendo tocar) e confere de novo em 5 s.
  def devolver(passagem, motivo)
    return voltar_para_quem_passou(passagem, motivo) if espera.principal_no_audio?

    conferindo = @call.with_lock do
      next unless @call.in_progress? && !Waha::Ligacoes::Passagem.em_andamento?(@call)

      gravar!(passagem.merge('fase' => 'conferindo', 'aceito_por' => nil, 'motivo' => motivo))
    end
    agendar(conferindo, TOLERANCIA) if conferindo
  end

  # Os 5 s de "conferindo" acabaram (ou o motor disse que quem passou voltou ao áudio).
  def conferir(id)
    passagem = tirar!(id)
    return if passagem.nil?
    return voltar_para_quem_passou(passagem, passagem['motivo']) if espera.principal_no_audio?

    comecar(passagem)
  end

  def comecar(anterior, rodada = 'quem_passou')
    tocar(anterior, rodada, rodada == 'quem_passou' ? [anterior['de']].compact : livres, RODADAS.fetch(rodada))
  end

  # A rodada acabou sem ninguém (`id`: a passagem ainda guardada, que sai agora e avisa quem a via tocar).
  def proxima(passagem, id = nil)
    # Já não é a passagem `id` (outra aba atendeu no meio): nada a fazer, a ligação segue com quem atendeu.
    return if id && tirar!(id).nil?

    return encerrar if passagem['rodada'] == 'livres'

    aviso.para(destinatarios(passagem), 'desfeita', motivo: 'nao_atendeu') if id
    comecar(passagem, 'livres')
  end

  # Quem atendeu na rodada não conectou ou saiu: toca de novo para os outros da rodada pelo tempo que falta.
  def continuar(passagem, id = nil)
    return if id && tirar!(id).nil?

    falta = passagem['desde'].to_i + RODADAS.fetch(passagem['rodada']).to_i - Time.zone.now.to_i
    restantes = passagem['para'] - [passagem['aceito_por']]
    return proxima(passagem) if restantes.empty? || falta <= 0

    tocar(passagem, passagem['rodada'], restantes, falta.seconds, desde: passagem['desde'])
  end

  private

  def tocar(anterior, rodada, para, tempo, desde: nil)
    return encerrar if para.empty?

    passagem = @call.with_lock do
      next nil unless @call.in_progress? && !Waha::Ligacoes::Passagem.em_andamento?(@call)

      rodada_nova = nova(de_quem: nil, de_nome: anterior['de_nome'], para: para, modo: 'direto', rodada: rodada)
      gravar!(desde ? rodada_nova.merge('desde' => desde) : rodada_nova)
    end
    return if passagem.nil?

    aviso.chegou(passagem)
    agendar(passagem, tempo)
  end

  # Sem o `resume` (o motor falhou), segue o resgate: ninguém fica preso na música.
  def voltar_para_quem_passou(passagem, motivo)
    espera.tirar_da_espera!
    aviso.para([passagem['de']], 'desfeita', motivo: motivo,
                                             colega: passagem['aceito_nome'] || User.find_by(id: passagem['para'].first)&.available_name)
  rescue Voice::CallErrors::CallAlreadyEnded
    nil
  rescue Voice::CallErrors::CallFailed => e
    Rails.logger.warn("[waha calls] passagem #{@call.id}: o cliente não voltou para quem passou (#{e.class})")
    comecar(passagem)
  end

  def livres
    Waha::Ligacoes::Colegas.new(call: @call, agent: nil).lista[:livres].pluck(:id)
  end

  def encerrar
    Waha::Ligacoes::Fim.sem_ninguem!(@call, @motor)
  end

  def espera
    @espera ||= Waha::Ligacoes::Espera.new(call: @call, motor: @motor)
  end
end
