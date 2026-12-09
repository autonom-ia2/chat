# A gravação da ligação (#3508, contrato c2y-calls-1 v1 + v1.1). O motor avisa (`call.recording`); o painel busca o
# arquivo, confere o sha256, guarda como anexo de áudio na linha da ligação e só então confirma ao motor (DELETE com o
# sha256), que apaga a cópia dele. Anexo da linha porque assim a gravação toca no player de áudio da conversa, entra nas
# Mídias da conversa e se baixa como os outros áudios.
#
# O aviso se repete (os lembretes do motor) e o job pode repetir: o que já está guardado só confirma de novo. Dois jobs
# da mesma ligação ao mesmo tempo: o segundo sai sem fazer nada (TRAVA), e o lembrete seguinte do motor cobre a falha.
#
# O estado que a conversa mostra fica em `meta['gravacao']` do `Call`:
#   estado: a_caminho | nao_gravada | pronta | parcial; atrasada: true (o motor marcou `overdue`);
#   parou_em: segundos gravados (parcial); equipe_avisada: true (a equipe da plataforma recebe o aviso).
class Waha::Ligacoes::Gravacao
  class ShaDiferente < StandardError; end

  CHAVE = 'gravacao'.freeze
  GUARDADAS = %w[pronta parcial].freeze
  TIPO = 'audio/ogg'.freeze
  TRAVA_TTL = 10.minutes.to_i

  def self.estado(call)
    call.meta.to_h.dig(CHAVE, 'estado')
  end

  # Junta `valores` ao estado da gravação e atualiza a linha na conversa de quem está com ela aberta.
  def self.marcar!(call, valores)
    call.merge_meta!(CHAVE => call.meta.to_h.fetch(CHAVE, {}).merge(valores.compact.stringify_keys))
    call.message&.send_update_event
  end

  def initialize(inbox:, evento:)
    @inbox = inbox
    @evento = evento.to_h.stringify_keys
  end

  def perform
    call = Call.waha.find_by(inbox_id: @inbox.id, provider_call_id: @evento['id'].to_s)
    return if call.nil?

    equipe_avisada = Waha::Ligacoes::AvisoDaEquipe.new(@inbox, @evento).avisar
    return self.class.marcar!(call, estado: 'nao_gravada', equipe_avisada: equipe_avisada) if @evento['status'] == 'skipped'
    return confirmar(call) if guardada?(call)

    self.class.marcar!(call, estado: 'a_caminho', atrasada: true, equipe_avisada: equipe_avisada) if @evento['overdue'] == true
    travar(call) { guardar(call) }
  end

  private

  def guardada?(call)
    GUARDADAS.include?(self.class.estado(call)) && call.meta.to_h.dig(CHAVE, 'sha256') == sha_anunciado
  end

  def guardar(call)
    Tempfile.create(%w[ligacao .ogg], binmode: true) do |arquivo|
      do_cabecalho = motor.gravacao(call.provider_call_id, arquivo)
      arquivo.flush
      sha = Digest::SHA256.file(arquivo.path).hexdigest
      raise ShaDiferente unless [sha_anunciado, do_cabecalho].compact_blank.all? { |anunciado| anunciado.casecmp?(sha) }

      arquivo.rewind
      anexar(call, arquivo)
      self.class.marcar!(call, estado: parcial? ? 'parcial' : 'pronta', sha256: sha, atrasada: false,
                               parou_em: (@evento['durationSeconds'].to_i if parcial?))
    end
    confirmar(call)
    Waha::Ligacoes::ResumoJob.perform_later(call.id)
  end

  # Sem a linha na conversa (o conector não a entregou), a gravação fica no registro da ligação: toca na página Ligações.
  def anexar(call, arquivo)
    dados = { io: arquivo, filename: nome_do_arquivo(call), content_type: TIPO }
    linha = linha_de(call)
    return call.recording.attach(dados) if linha.nil?

    linha.attachments.create!(account_id: call.account_id, file_type: :audio, file: dados, meta: { 'gravacao_da_ligacao' => true })
  end

  # A linha da ligação na conversa. A ligação atendida antes desta entrega nasceu sem ela: procura e guarda.
  def linha_de(call)
    return call.message if call.message

    linha = Waha::Ligacoes::LinhaDaConversa.achar(@inbox, call.provider_call_id)
    call.update!(message: linha) if linha
    linha
  end

  def confirmar(call)
    motor.confirmar_gravacao(call.provider_call_id, call.meta.to_h.dig(CHAVE, 'sha256'))
  end

  def travar(call)
    chave = "waha:ligacao:gravacao:#{call.id}"
    return unless ::Redis::Alfred.set(chave, 1, nx: true, ex: TRAVA_TTL)

    begin
      yield
    ensure
      ::Redis::Alfred.delete(chave)
    end
  end

  def nome_do_arquivo(call)
    "ligacao-#{call.created_at.in_time_zone(Time.zone).strftime('%Y-%m-%d-%H%M')}.ogg"
  end

  def parcial?
    @evento['partial'] == true
  end

  def sha_anunciado
    @evento['sha256'].to_s.presence
  end

  def motor
    @motor ||= Waha::Ligacoes::Motor.new(@inbox)
  end
end
