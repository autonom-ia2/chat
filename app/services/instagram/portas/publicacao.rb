# Põe no Instagram as perguntas que o dono mandou publicar (#4012). Roda no job, uma por vez por caixa.
#
# - Nunca publica sem ter lido o que já está lá, e guarda a cópia (`antes`) antes de publicar: a Meta troca tudo de uma vez.
# - Uma mudança nossa por cima de outra nossa não apaga a cópia do que era do dono. Voltar para as de antes manda a cópia como
#   veio, com os idiomas e os `payload` de quem as criou.
# - O Instagram não respondeu: `falhou`, e o job tenta de novo. A caixa pede login: `falhou`, e a conferência retoma depois
#   que entrarem de novo. Respondeu que não: `recusada`, e a IA escreve versões mais curtas em `sugestao`.
class Instagram::Portas::Publicacao
  GRUPOS = Instagram::Portas::Grupos
  NA_FILA = Instagram::Portas::Perguntas::NA_FILA

  def initialize(porta)
    @porta = porta
    @lista = porta.perguntas
    @instagram = Instagram::Portas::NoInstagram.new(porta.inbox.channel)
  end

  # false: vale tentar de novo mais tarde.
  def call
    return true unless NA_FILA.include?(@porta.estado) && @lista.any?
    return parar_no_login if @instagram.precisa_entrar?

    grupos = @instagram.ler
    return falhar('leitura') if grupos.nil?

    concluir(grupos, @instagram.publicar(preparar(grupos)))
  end

  private

  # O que vai para o Instagram, com a cópia do que sai já guardada.
  def preparar(grupos)
    @volta = @lista == GRUPOS.textos(@porta.antes)
    return @porta.antes if @volta

    do_dono = GRUPOS.textos(grupos).any? && !GRUPOS.nossos?(grupos)
    @porta.with_lock { @porta.update!(antes: grupos) } if @porta.antes.nil? || do_dono
    GRUPOS.de(@lista)
  end

  def concluir(grupos, resultado)
    return publicada(grupos) if resultado.ok
    return falhar(resultado.error_code) if resultado.token_invalid? || resultado.transient?

    recusada(resultado)
  end

  # Na volta, a cópia só troca depois de publicada: até lá é ela que vai para o Instagram.
  def publicada(grupos)
    anotar(estado: 'publicada', publicada_em: Time.current, erro_codigo: nil, tentativas: 0,
           antes: @volta && GRUPOS.textos(grupos).any? ? grupos : @porta.antes)
    true
  end

  def parar_no_login
    falhar('login')
    true
  end

  def falhar(codigo)
    anotar(estado: 'falhou', erro_codigo: codigo&.to_s, updated_at: Time.current)
    false
  end

  # Sem permissão, encurtar não resolve: sem sugestão, a tela leva ao suporte.
  def recusada(resultado)
    curtas = resultado.scope_error? ? [] : Instagram::Portas::EscreverPerguntas.new(@porta.inbox).call(encurtar: @lista)
    anotar(estado: 'recusada', erro_codigo: resultado.error_code&.to_s, tentativas: @porta.tentativas + 1, sugestao: curtas)
    true
  end

  # O dono pode ter mudado as perguntas enquanto o Instagram respondia: o resultado desta lista não vale para a nova.
  def anotar(campos)
    @porta.with_lock { @porta.update!(campos) if @porta.perguntas == @lista && NA_FILA.include?(@porta.estado) }
  end
end
