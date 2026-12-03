# Quem falou no grupo, nos textos que o servidor monta (#3355). Espelho da regra da tela (#3329,
# components-next/conversa-canal/nomeNoGrupo.js). Na mensagem recebida em grupo, o conector do WAHA grava uma 1ª linha com
# o nome e o código da pessoa, uma linha em branco e o texto dela:
#   👥 *Ana (5511912345678@c.us)*   👥 *5511912345678@c.us*
#   👥 *Ana (123456789012345@lid)*  👥 *123456789012345@lid*
# Só essa linha exata muda, e só na leitura: o `content` gravado fica como está. O negrito que a pessoa digita não se
# confunde com ela: o conector o grava com dois asteriscos.
module Waha::QuemFalouNoGrupo
  INICIO = '👥 *'.freeze
  FIM = '*'.freeze
  ICONE = '👥 '.freeze
  SEM_NOME = 'waha.participante_do_grupo'.freeze
  QUEBRA = "\n".freeze
  # O aviso que o conector grava como nota quando não consegue trazer a mensagem. Em grupo, ele vem embaixo da mesma
  # linha. O começo é igual em todos os idiomas do conector.
  AVISOS_DO_CONECTOR = ['⚠️ **', '🖼️⚠️ **'].freeze
  # Letras que ocupam lugar e não aparecem (formato do `String#delete`): um nome só com elas não mostra ninguém.
  INVISIVEIS = "\u00AD\u115F\u1160\u200B-\u200F\u202A-\u202E\u2060-\u206F\u2800\u3164\uFFA0".freeze

  module_function

  # O texto para mostrar: só o nome de quem falou; sem nome, o telefone; só com o código, "Participante do grupo".
  def texto(mensagem)
    linha, quem = linha_do_conector(mensagem)
    return mensagem.content unless quem

    "#{ICONE}#{nome_na_tela(quem)}#{mensagem.content.delete_prefix(linha)}"
  end

  # Só o que a pessoa escreveu, para o texto que sai da conversa; nil quando ela não escreveu nada.
  def sem_quem_falou(mensagem)
    linha, quem = linha_do_conector(mensagem)
    return mensagem.content unless quem

    mensagem.content.delete_prefix(linha).delete_prefix(QUEBRA).delete_prefix(QUEBRA).presence
  end

  # [a linha, { nome:, codigo: }], ou nil quando a mensagem não começa com a linha do conector.
  def linha_do_conector(mensagem)
    return unless mensagem.content.to_s.start_with?(INICIO)

    linha = mensagem.content.lines(chomp: true).first
    return unless mensagem.private? ? aviso_do_conector?(mensagem.content.delete_prefix(linha)) : mensagem.incoming?

    quem = ler(linha.delete_prefix(INICIO).delete_suffix(FIM)) if linha.end_with?(FIM)
    [linha, quem] if quem && Waha::RichNative::Inbound.waha_inbox?(mensagem)
  end

  # A nota que o próprio conector escreveu, e não a equipe.
  def aviso_do_conector?(resto)
    resto.lstrip.start_with?(*AVISOS_DO_CONECTOR)
  end

  def ler(participante)
    return { nome: '', codigo: participante } if Waha::NomeAutomatico.codigo?(participante)

    nome, separador, resto = participante.rpartition(' (')
    codigo = resto.delete_suffix(')')
    { nome: nome.strip, codigo: codigo } if separador.present? && resto.end_with?(')') && Waha::NomeAutomatico.codigo?(codigo)
  end

  def nome_na_tela(quem)
    numero = Waha::NomeAutomatico.numero_do_codigo(quem[:codigo])
    digitos = quem[:codigo].split('@').first
    # O próprio número no lugar do nome não é nome.
    return quem[:nome] unless quem[:nome].delete(INVISIVEIS).blank? || [digitos, "+#{digitos}"].include?(quem[:nome])

    telefone = Waha::NomeAutomatico.telefone(numero) if numero
    # Número que não é de telefone volta cru: o conector põe @c.us também no endereço que não conhece.
    telefone.nil? || telefone == "+#{numero}" ? I18n.t(SEM_NOME) : telefone
  end
end
