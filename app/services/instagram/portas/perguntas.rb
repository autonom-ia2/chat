# As perguntas prontas do Direct de uma caixa (#4012), do lado da tela: o que o dono quer, o que está no Instagram e em que
# pé está. Quem publica é o job (Instagram::Portas::Publicacao).
#
# - Nada vai ao Instagram sem um toque do dono.
# - `conferir!` lê o Instagram e só anota. Se trocaram as perguntas por fora, não desfaz: `mudou_fora`, e o dono escolhe.
# - `antes` é o outro conjunto: o que estava no Instagram, como veio, para o dono poder voltar a ele.
class Instagram::Portas::Perguntas
  FLAG = 'instagram_portas_de_entrada'.freeze
  TIPO = 'perguntas'.freeze
  GRUPOS = Instagram::Portas::Grupos
  # Logo depois de publicar ou tirar, a leitura da Meta pode ainda trazer o de antes.
  ASSENTA = 10.minutes
  # Sem novidade há mais que isso, a conferência põe outro job na fila.
  PARADA = 5.minutes
  NA_FILA = %w[publicando falhou].freeze
  # Uma ida por vez ao Instagram de cada caixa, para publicar ou tirar. Cobre a leitura, a publicação e a IA que encurta.
  TRAVA = 45.seconds
  # Mais que a soma das esperas do job.
  VEZ_VALE = 1.day
  # A IA não escreveu: a tela aberta de novo não espera por ela outra vez logo em seguida.
  NOVA_SUGESTAO = 10.minutes
  # O Guia diz onde fica e não faz pela pessoa: o que aparece no Instagram do cliente sai do toque dela, na tela que mostra o
  # que já está lá. Conferir e escrever são partes dessa tela, e nem entram no catálogo.
  SO_NA_TELA_DO_GUIA = ['PUT inboxes/:inbox_id/instagram_perguntas', 'PATCH inboxes/:inbox_id/instagram_perguntas',
                        'DELETE inboxes/:inbox_id/instagram_perguntas',
                        'POST inboxes/:inbox_id/instagram_perguntas/ficar'].index_with('instagram_perguntas').freeze
  FORA_DO_GUIA = ['GET inboxes/:inbox_id/instagram_perguntas', 'POST inboxes/:inbox_id/instagram_perguntas/conferir',
                  'POST inboxes/:inbox_id/instagram_perguntas/escrever'].freeze

  attr_reader :inbox

  def self.ligada?(account)
    account.feature_enabled?(FLAG)
  end

  def self.trava(porta_id)
    "instagram_portas:publicar:#{porta_id}"
  end

  # Cada publicação tem a sua vez: as novas tentativas de uma anterior param, em vez de somar chamadas à Meta.
  def self.nova_vez(porta_id)
    SecureRandom.hex(8).tap { |vez| Rails.cache.write(chave_da_vez(porta_id), vez, expires_in: VEZ_VALE) }
  end

  def self.passou_a_vez?(porta_id, vez)
    atual = Rails.cache.read(chave_da_vez(porta_id)) if vez
    atual.present? && atual != vez
  end

  def self.chave_da_vez(porta_id)
    "instagram_portas:vez:#{porta_id}"
  end

  def initialize(inbox)
    @inbox = inbox
    @instagram = Instagram::Portas::NoInstagram.new(inbox.channel)
  end

  def porta
    @porta ||= Instagram::Porta.find_or_initialize_by(account_id: inbox.account_id, inbox_id: inbox.id, tipo: TIPO)
  end

  # 'ok' | 'falhou' (o Instagram não respondeu) | 'entrar' (o login caiu)
  def conferir!
    return 'entrar' if @instagram.precisa_entrar?

    grupos = @instagram.lidos || @instagram.ler
    return @instagram.precisa_entrar? ? 'entrar' : 'falhou' if grupos.nil?

    com_trava { anotar(grupos) }
    retomar if parada?
    'ok'
  end

  def precisa_entrar?
    @instagram.precisa_entrar?
  end

  # O que está no Instagram pela última conferência; nil se ninguém leu agora há pouco.
  def no_instagram
    return [] if @tirou

    @instagram.lidos && GRUPOS.textos(@instagram.lidos)
  end

  # Vazio quando o outro conjunto é o mesmo de agora.
  def de_antes
    textos = GRUPOS.textos(porta.antes)
    textos == porta.perguntas ? [] : textos
  end

  # As primeiras perguntas, escritas pela IA uma vez e guardadas até o dono aceitar as dele.
  def sugerir!(escritor)
    return unless pode_sugerir?

    escritas = escritor.call
    return Rails.cache.write(chave_da_sugestao, true, expires_in: NOVA_SUGESTAO) if escritas.empty?

    com_trava { porta.update!(sugestao: escritas) if porta.sugestao.empty? }
  end

  def pode_sugerir?
    porta.perguntas.empty? && porta.sugestao.empty? && !Rails.cache.exist?(chave_da_sugestao)
  end

  # Levanta ActiveRecord::RecordInvalid quando não há pergunta, ou uma não cabe ou não é texto.
  def publicar!(textos)
    lista = Array(textos).map { |texto| texto.is_a?(String) ? texto.squish : texto }.compact_blank.uniq
    com_trava do
      porta.perguntas = lista
      porta.errors.add(:perguntas, :blank) if lista.empty?
      raise ActiveRecord::RecordInvalid, porta if lista.empty?

      porta.update!(estado: 'publicando', erro_codigo: nil)
    end
    Instagram::Portas::PublicarPerguntasJob.perform_later(porta.id, vez: self.class.nova_vez(porta.id))
  end

  # O dono fica com as que estão no Instagram: nada é escrito lá. As que estavam aqui viram o outro conjunto.
  # false quando não há o que escolher.
  def ficar!
    com_trava do
      atuais = GRUPOS.textos(porta.antes)
      next false if atuais.empty? || %w[rascunho mudou_fora].exclude?(porta.estado)

      nossas = porta.perguntas
      porta.perguntas = atuais
      porta.antes = GRUPOS.de(nossas) if nossas.any?
      porta.update!(estado: 'publicada', publicada_em: Time.current, erro_codigo: nil, tentativas: 0)
    end
  end

  # 'saiu' | 'continuam' (vimos que estão lá) | 'nao_sabemos' (nem a releitura respondeu, ou ainda estamos publicando) |
  # 'entrar' (o login caiu: tentar de novo não resolve) | 'nao_vimos' (não deu para ler, e nada foi apagado) | 'mudaram' (as
  # que estão lá não são as `vistas` por quem confirmou, e nada foi apagado).
  # Depois de uma recusa, saem as de antes, que continuavam lá: o estado fica, com as recusadas e as mais curtas na tela.
  # A trava é a do job: sem ela, uma publicação em andamento chegaria depois e as poria de volta.
  def retirar!(vistas: nil)
    return 'entrar' if @instagram.precisa_entrar?
    return 'nao_sabemos' if porta.new_record?

    trava = Redis::LockManager.new
    chave = self.class.trava(porta.id)
    return 'nao_sabemos' unless trava.lock(chave, TRAVA)

    begin
      apagar_do_instagram(vistas || porta.perguntas)
    ensure
      trava.unlock(chave)
    end
  end

  private

  # Se o dono mandou publicar enquanto o Instagram respondia, vale a publicação, que o job faz em seguida.
  def apagar_do_instagram(vistas)
    vista = porta.reload.updated_at
    saem = @instagram.ler
    motivo = nao_apagar(saem, vistas)
    return motivo if motivo

    resultado = @instagram.apagar
    return 'entrar' if resultado.token_invalid?

    ainda = ainda_la unless resultado.ok
    return ainda if ainda

    porta.with_lock do
      porta.update!(depois_de_tirar(saem)) if porta.updated_at == vista
    end
    @tirou = true
    'saiu'
  end

  # Sem ver o que está lá, ou com outras no lugar das que a pessoa viu, nada é apagado. nil: pode apagar.
  def nao_apagar(saem, vistas)
    return @instagram.precisa_entrar? ? 'entrar' : 'nao_vimos' if saem.nil?

    'mudaram' if trocadas?(GRUPOS.textos(saem), vistas)
  end

  # O que a pessoa viu tem de ser o que está lá. Logo depois de publicar, a leitura pode ainda trazer as de antes: valem as
  # que publicamos.
  def trocadas?(textos, vistas)
    textos = porta.perguntas if porta.estado == 'publicada' && !assentou?
    textos.any? && textos != vistas
  end

  # As que saem depois de uma recusa viram o outro conjunto, para o dono poder voltar a elas. Se eram nossas, não tomam o
  # lugar do que era do dono.
  def depois_de_tirar(saem)
    return { estado: 'retirada', publicada_em: nil, erro_codigo: nil, tentativas: 0 } unless porta.estado == 'recusada'
    return {} if GRUPOS.textos(saem).empty?

    copia_do_dono = GRUPOS.textos(porta.antes).any? && !GRUPOS.nossos?(porta.antes)
    copia_do_dono && GRUPOS.nossos?(saem) ? {} : { antes: saem }
  end

  # O Instagram pode ter apagado e a resposta não ter chegado: só a releitura diz. nil quando saíram.
  def ainda_la
    grupos = @instagram.ler
    return @instagram.precisa_entrar? ? 'entrar' : 'nao_sabemos' if grupos.nil?

    'continuam' if GRUPOS.textos(grupos).any?
  end

  def chave_da_sugestao
    "instagram_portas:sem_sugestao:#{inbox.id}"
  end

  def com_trava(&)
    criar if porta.new_record?
    porta.with_lock(&)
  end

  # Outra aba pode ter criado a linha primeiro.
  def criar
    porta.save!
  rescue ActiveRecord::RecordNotUnique, ActiveRecord::RecordInvalid
    @porta = Instagram::Porta.find_by!(inbox_id: inbox.id, tipo: TIPO)
  end

  def anotar(grupos)
    textos = GRUPOS.textos(grupos)
    case porta.estado
    when 'rascunho', 'retirada' then anotar_sem_publicar(grupos, textos)
    when 'publicada', 'mudou_fora' then anotar_publicada(grupos, textos)
    end
    porta.save! if porta.changed?
  end

  # O que já está lá é do dono: a tela mostra e pergunta.
  def anotar_sem_publicar(grupos, textos)
    porta.antes = grupos if porta.antes.nil?
    return if textos.empty? || (porta.estado == 'retirada' && !assentou?)

    porta.antes = grupos
    porta.estado = 'rascunho'
  end

  def anotar_publicada(grupos, textos)
    return porta.estado = 'publicada' if textos == porta.perguntas
    return if porta.estado == 'publicada' && !assentou?
    return porta.estado = 'retirada' if textos.empty?

    porta.antes = grupos
    porta.estado = 'mudou_fora'
  end

  def assentou?
    porta.updated_at < ASSENTA.ago
  end

  # A que parou no login não tem outra tentativa marcada: volta assim que entrarem de novo.
  def parada?
    NA_FILA.include?(porta.estado) && (porta.erro_codigo == 'login' || porta.updated_at < PARADA.ago)
  end

  # Só depois de uma leitura que deu certo: o Instagram voltou a responder, e o dono não espera a próxima tentativa do job, que
  # pode estar a horas daqui. Uma tentativa só, sem abrir outra série de esperas.
  def retomar
    Instagram::Portas::PublicarPerguntasJob.perform_later(porta.id, tentativa: Instagram::Portas::PublicarPerguntasJob::ESPERAS.size)
  end
end
