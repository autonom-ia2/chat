# A gravação da ligação (#3508, contrato c2y-calls-1 v1 + v1.1). O motor avisa (`call.recording`); o painel busca o
# arquivo, confere o sha256, guarda como anexo de áudio na linha da ligação e só então confirma ao motor (DELETE com o
# sha256), que apaga a cópia dele. Anexo da linha porque assim a gravação toca no player de áudio da conversa, entra nas
# Mídias da conversa e se baixa como os outros áudios.
#
# O aviso se repete (os lembretes do motor) e o job pode repetir: o que já está guardado só confirma de novo. Dois jobs
# da mesma ligação ao mesmo tempo: o segundo sai sem fazer nada (TRAVA), e o lembrete seguinte do motor cobre a falha.
#
# "Guardado" é o arquivo no armazenamento, não o registro do anexo (#3565). O arquivo sobe antes de o anexo existir,
# para o envio não depender dos `after_commit` do anexo (no `load_defaults 7.0` eles rodam na ordem inversa, e o erro
# de um callback do Enterprise já impediu o envio). E nada se confirma ao motor sem o arquivo lá: o registro que ficou
# sem ele baixa de novo do motor e sobe outra vez.
#
# O motor entrega OGG; o painel guarda em MP3, o formato que abre em qualquer celular e computador de quem baixa a
# gravação. O sha256 conferido e confirmado ao motor é o do arquivo dele, antes da conversão.
#
# O estado que a conversa mostra fica em `meta['gravacao']` do `Call`:
#   estado: a_caminho | nao_gravada | pronta | parcial; atrasada: true (o motor marcou `overdue`);
#   parou_em: segundos gravados (parcial); equipe_avisada: true (a equipe da plataforma recebe o aviso).
class Waha::Ligacoes::Gravacao
  class ShaDiferente < StandardError; end
  class ConversaoFalhou < StandardError; end

  CHAVE = 'gravacao'.freeze
  GUARDADAS = %w[pronta parcial].freeze
  TIPO = 'audio/mpeg'.freeze
  # Estéreo sem `joint_stereo`: cada lado fica no seu canal, sem mistura, que é como o resumo separa cliente e atendente.
  # `-timelimit` (segundos de CPU) para o ffmpeg que travou antes de a TRAVA_TTL vencer; uma hora de ligação leva segundos.
  MP3 = %w[-timelimit 300 -map 0:a:0 -c:a libmp3lame -b:a 96k -joint_stereo 0 -f mp3].freeze
  TRAVA_TTL = 10.minutes.to_i

  def self.estado(call)
    call.meta.to_h.dig(CHAVE, 'estado')
  end

  # Junta `valores` ao estado da gravação e atualiza a linha na conversa de quem está com ela aberta. Lê o estado com a
  # linha travada: o aviso de fim (StatusJob) e a gravação (GravacaoJob) chegam em paralelo, e o que chega atrasado não
  # apaga o que o outro gravou. A gravação guardada (pronta ou parcial) não volta para "a caminho" nem "não gravada".
  def self.marcar!(call, valores)
    novos = valores.compact.stringify_keys
    call.with_lock do
      atual = call.meta.to_h.fetch(CHAVE, {})
      next if GUARDADAS.include?(atual['estado']) && novos.key?('estado') && GUARDADAS.exclude?(novos['estado'])

      call.merge_meta!(CHAVE => atual.merge(novos))
    end
    call.message&.send_update_event
  end

  def initialize(inbox:, evento:)
    @inbox = inbox
    @evento = evento.to_h.stringify_keys
  end

  def perform
    call = ligacao
    return if call.nil?

    equipe_avisada = Waha::Ligacoes::AvisoDaEquipe.new(@inbox, @evento).avisar
    return self.class.marcar!(call, estado: 'nao_gravada', equipe_avisada: equipe_avisada) if nao_gravada?
    return confirmar_guardada(call) if guardada?(call)

    self.class.marcar!(call, estado: 'a_caminho', atrasada: true, equipe_avisada: equipe_avisada) if @evento['overdue'] == true
    travar(call) { guardar(call) }
  end

  private

  def ligacao
    Call.waha.find_by(inbox_id: @inbox.id, provider_call_id: @evento['id'].to_s)
  end

  # O motor devia gravar e não pôde (disco no teto, erro de disco).
  def nao_gravada?
    @evento['status'] == 'skipped'
  end

  def guardada?(call)
    GUARDADAS.include?(self.class.estado(call)) && call.meta.to_h.dig(CHAVE, 'sha256') == sha_anunciado &&
      no_armazenamento?(call.recording_file)
  end

  def guardar(call)
    Tempfile.create(%w[ligacao .ogg], binmode: true) do |arquivo|
      do_cabecalho = motor.gravacao(call.provider_call_id, arquivo)
      arquivo.flush
      sha = Digest::SHA256.file(arquivo.path).hexdigest
      raise ShaDiferente unless [sha_anunciado, do_cabecalho].compact_blank.all? { |anunciado| anunciado.casecmp?(sha) }

      arquivo.rewind
      anexar(call, arquivo)
      self.class.marcar!(call, estado: parcial? ? 'parcial' : 'pronta', sha256: sha, atrasada: false, guardada_em: Time.current.to_i,
                               parou_em: (@evento['durationSeconds'].to_i if parcial?))
    end
    confirmar_guardada(call)
  end

  # O resumo é pedido antes da confirmação ao motor: se o DELETE falha, o lembrete seguinte do motor passa por aqui de
  # novo, e a ligação ainda sem resumo ganha o pedido (o ResumoJob faz um só por ligação).
  def confirmar_guardada(call)
    Waha::Ligacoes::ResumoJob.perform_later(call.id) if Waha::Ligacoes::Resumo.estado(call).nil?
    confirmar(call)
  end

  # Sem a linha na conversa (o conector não a entregou), a gravação fica no registro da ligação: toca na página Ligações.
  # Uma gravação só: o job repetido depois de anexar (falhou o que vem depois) não cria um segundo áudio; o anexo que
  # ficou sem o arquivo no armazenamento recebe o arquivo enviado agora.
  def anexar(call, arquivo)
    linha = linha_de(call)
    existente = gravacao_existente(call, linha)
    return if existente && no_armazenamento?(existente)

    blob = subir_em_mp3(call, arquivo.path)
    # `update!`, não `attach`: o `attach` que não salva devolve nil calado, e a gravação seria confirmada sem o arquivo.
    return existente.record.update!(existente.name => blob) if existente
    return call.update!(recording: blob) if linha.nil?

    linha.attachments.create!(account_id: call.account_id, file_type: :audio, file: blob, meta: { 'gravacao_da_ligacao' => true })
  end

  def subir_em_mp3(call, original)
    Tempfile.create(%w[ligacao .mp3], binmode: true) do |mp3|
      _saida, erro, status = Open3.capture3('ffmpeg', '-nostdin', '-loglevel', 'error', '-y', '-i', original, *MP3, mp3.path)
      raise ConversaoFalhou, erro.to_s.lines.first.to_s.strip unless status.success?

      File.open(mp3.path, 'rb') { |io| ActiveStorage::Blob.create_and_upload!(io: io, filename: nome_do_arquivo(call), content_type: TIPO) }
    end
  end

  def gravacao_existente(call, linha)
    return linha.attachments.find { |anexo| anexo.meta.to_h['gravacao_da_ligacao'] == true }&.file if linha

    call.recording if call.recording.attached?
  end

  def no_armazenamento?(arquivo)
    arquivo&.attached? && arquivo.blob.service.exist?(arquivo.blob.key)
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
    "ligacao-#{call.created_at.in_time_zone(Time.zone).strftime('%Y-%m-%d-%H%M')}.mp3"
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
