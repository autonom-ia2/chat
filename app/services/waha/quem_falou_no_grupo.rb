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
  INVISIVEIS = "\u00AD\u115F\u1160\u200B-\u200F\u202A-\u202E\u2060-\u206F\u2800\u3164\uFEFF\uFFA0".freeze
  # A última linha que o conector acrescenta, entre crases, na mensagem que chega atrasada ou do histórico: a data dela.
  DATAS_DO_CONECTOR = ['`🗓️ ', '`📥🗓️ '].freeze
  FIM_DA_DATA = '`'.freeze

  module_function

  # O texto para mostrar: só o nome de quem falou; sem nome, o telefone; só com o código, "Participante do grupo".
  def texto(mensagem)
    linha, quem = linha_do_conector(mensagem)
    return mensagem.content unless quem

    "#{ICONE}#{nome_na_tela(quem)}#{mensagem.content.delete_prefix(linha)}"
  end

  # Só o que a pessoa escreveu, para o texto que sai da conversa; nil quando ela não escreveu nada. `texto`: outro texto
  # dela com a mesma 1ª linha (o original da lista que chegou, sem as opções).
  def sem_quem_falou(mensagem, texto = mensagem.content)
    linha, quem = linha_do_conector(mensagem)
    return texto unless quem

    sem_data(texto.delete_prefix(linha).delete_prefix(QUEBRA).delete_prefix(QUEBRA)).presence
  end

  def sem_data(escrito)
    ultima = escrito.lines.last.to_s
    return escrito unless ultima.start_with?(*DATAS_DO_CONECTOR) && ultima.end_with?(FIM_DA_DATA)

    escrito.delete_suffix(ultima).delete_suffix(QUEBRA)
  end

  # [a linha, { nome:, codigo: }], ou nil quando a mensagem não começa com a linha do conector.
  def linha_do_conector(mensagem)
    return unless mensagem.content.to_s.start_with?(INICIO)

    linha = mensagem.content.lines(chomp: true).first
    return unless mensagem.private? ? aviso_do_conector?(mensagem.content.delete_prefix(linha)) : mensagem.incoming?

    quem = quem_da_linha(linha)
    [linha, quem] if quem && Waha::RichNative::Inbound.waha_inbox?(mensagem)
  end

  # { nome:, codigo: } da 1ª linha que o conector grava, ou nil quando a linha não é dele.
  def quem_da_linha(linha)
    ler(linha.delete_prefix(INICIO).delete_suffix(FIM)) if linha.start_with?(INICIO) && linha.end_with?(FIM)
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
    return quem[:nome] unless sem_nome?(quem)

    telefone = Waha::NomeAutomatico.telefone(numero) if numero
    # Número que não é de telefone volta cru: o conector põe @c.us também no endereço que não conhece.
    telefone.nil? || telefone == "+#{numero}" ? I18n.t(SEM_NOME) : telefone
  end

  # O próprio número ou código no lugar do nome não é nome.
  def sem_nome?(quem)
    digitos = quem[:codigo].split('@').first
    quem[:nome].delete(INVISIVEIS).blank? || Waha::NomeAutomatico.codigo?(quem[:nome]) || [digitos, "+#{digitos}"].include?(quem[:nome])
  end
end
