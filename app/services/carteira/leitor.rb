# O leitor de apólice em PDF (E6, #2899). Recebe o caminho de um PDF e devolve o que leu dele
# (Carteira::Leitor::Resultado). NÃO grava nada: nem apólice, nem pessoa, nem item de leitura. Quem chama decide.
#
#   resultado = Carteira::Leitor.new(account: account, ocr: true).ler(caminho, documento: '123.456.789-00')
#   resultado.lido?      # => true
#   resultado.campos     # => { 'seguradora' => '...', 'numero' => '...', 'fim_vigencia' => '2027-11-12', ... }
#                        #    só o que pode ser gravado; telefone e e-mail nunca estão aqui
#   resultado.duvidas    # => ['bem', 'corretora']           (os campos que ficaram em "não achei")
#   resultado.valores_a_confirmar # => { 'segurado_telefone' => '11999990001' }   (achados que só valem depois de
#                                 #    alguém confirmar: telefone, e-mail e o valor sem "R$"; `a_confirmar` são os nomes)
#   resultado.recusa     # => nil | 'leitura_desligada' | 'nao_e_apolice' | 'nao_deu_para_ler'
#
# Passos:
# 1. a conta precisa ter a leitura liberada (Carteira::Leitor::Liberado); sem a chave, `leitura_desligada`, sem abrir
#    o arquivo e sem chamar o modelo. Quem pergunta ao modelo (Carteira::Leitor::Campos) confere a chave de novo;
# 2. texto por página, sem IA, e a escolha das páginas por valor exato: o CPF/CNPJ quando quem chama já sabe quem é o
#    segurado (`documento:`, com as páginas vizinhas), senão o nome (`nome:`), senão as primeiras páginas
#    (Carteira::Leitor::Paginas);
# 3. página escolhida sem texto: OCR local só dela, e só com `ocr: true` (quem passa isso roda em job);
# 4. só as páginas escolhidas vão ao modelo, que responde num esquema fechado se é uma apólice e o que está em cada
#    campo, com "não achei" por campo (Carteira::Leitor::Campos). Cada valor é conferido contra o que está escrito,
#    inteiro, numa das páginas enviadas (Carteira::Leitor::Ancora);
#    O "não é uma apólice" da IA não vale sozinho (#4222): se o papel confere com o `cadastro:` (Carteira::Leitor::DoCadastro), ele é
#    aceito com o que está no cadastro; se não, ela lê mais uma vez, e só dois "não" recusam;
# 5. telefone e e-mail só da página do CPF/CNPJ do segurado (Carteira::Leitor::ContatoDoSegurado), e sempre "a
#    confirmar": saem em `valores_a_confirmar`, fora de `campos`, e quem recebe mostra para a pessoa confirmar antes de
#    gravar na ficha. O valor do seguro escrito sem "R$" antes vai pelo mesmo caminho.
#
# Nunca levanta por causa do arquivo ou do modelo: arquivo que não existe, grande demais, com senha ou quebrado, PDF
# sem texto, conta sem a IA configurada e falha do modelo viram `nao_deu_para_ler`, com o `motivo` para registro. Erro
# de programação sobe.
#
# A IA é a da conta (Carteira::Leitor::Campos). `cliente:` troca o cliente (a bateria com gabarito e os specs).
#
# Nada do PDF vai para log: só a conta, o motivo e a contagem de páginas.
#
# PARA QUEM FOR CHAMAR DE UM JOB (E6.2 em diante):
# - o argumento do job é só o id do item da leitura (Carteira::LeituraItem). O job busca o item, baixa o PDF dele e
#   tira `documento:` e `nome:` do que já está no banco. CPF, CNPJ, nome, telefone e caminho de arquivo NUNCA são
#   argumento de job: argumento de job fica gravado na fila e aparece em log e em painel;
# - `ocr: true` só dentro de job. Rasterizar e ler uma página leva segundos e usa processo externo; dentro de uma
#   requisição o leitor é chamado sem OCR (o padrão), e a página sem texto simplesmente não é lida;
# - o Resultado não vai para log, cache nem argumento de outro job: `campos` é dado de cliente. O que pode sair dele
#   para `totais` e para log são a recusa, o motivo e as contagens.
class Carteira::Leitor
  include Carteira::Leitor::Reservado

  def initialize(account:, ocr: false, cliente: nil)
    @account = account
    @ocr = ocr
    @cliente = cliente
  end

  # cadastro: o Carteira::Leitor::DoCadastro com que o papel pode conferir.
  def ler(caminho, documento: nil, nome: nil, cadastro: nil)
    return Resultado.recusado(Resultado::DESLIGADA) unless Liberado.para?(@account)

    paginas = Paginas.new(caminho, documento: documento, nome: nome, ocr: @ocr)
    ler_as_paginas(paginas, cadastro)
  rescue Paginas::Ilegivel => e
    # O motivo da página (nao_existe, grande_demais, nao_e_pdf ou a classe do erro do leitor de PDF) segue para o
    # registro: é um código nosso ou um nome de classe, nunca texto do arquivo.
    nao_deu(:pdf_ilegivel, paginas, detalhe: e.message)
  rescue Campos::Desligada
    Resultado.recusado(Resultado::DESLIGADA)
  rescue Campos::SemIa
    nao_deu(:sem_ia, paginas)
  rescue Campos::FalhouPago
    nao_deu(:modelo_falhou, paginas, enviadas: paginas.escolhidas)
  rescue Campos::Falhou
    # Sem crédito, chave recusada ou IA fora do ar: nada foi cobrado, e dá para tentar de novo depois.
    nao_deu(:ia_fora_do_ar, paginas, enviadas: paginas.escolhidas)
  end

  private

  def ler_as_paginas(paginas, cadastro)
    escolhidas = paginas.escolhidas
    return nao_deu(:sem_texto, paginas) if escolhidas.empty?

    lido = perguntar(escolhidas, cadastro)
    enviadas = escolhidas.map(&:numero)
    return Resultado.recusado(Resultado::NAO_E_APOLICE, paginas_total: paginas.total, paginas_enviadas: enviadas) unless lido.e_apolice

    contato = ContatoDoSegurado.new(escolhidas, documento: lido.campos['segurado_documento'], numero: lido.campos['numero'])
    Resultado.lido(campos: lido.campos, a_confirmar: lido.a_confirmar.merge(contato.call(lido.resposta)), paginas_total: paginas.total,
                   paginas_enviadas: enviadas)
  end

  def perguntar(escolhidas, cadastro)
    pergunta = Campos.new(account: @account, cliente: @cliente)
    lido = pergunta.ler(escolhidas)
    return lido if lido.e_apolice

    do_cadastro = cadastro&.campos(escolhidas)
    return contar(:confere_com_o_cadastro, Campos::Lido.new(e_apolice: true, campos: do_cadastro, a_confirmar: {}, resposta: {})) if do_cadastro

    segunda = pergunta.ler(escolhidas)
    contar(segunda.e_apolice ? :aceito_na_segunda : :recusado_duas_vezes, segunda)
  end

  # Quantas vezes o primeiro "não" da IA estava errado: só a conta e o que aconteceu.
  def contar(o_que, lido)
    Rails.logger.info("[carteira][leitor] account_id=#{@account.id} primeiro_nao=#{o_que}")
    lido
  end

  def nao_deu(motivo, paginas, enviadas: [], detalhe: nil)
    com_detalhe = detalhe ? " detalhe=#{detalhe}" : ''
    Rails.logger.warn("[carteira][leitor] account_id=#{@account.id} nao_deu_para_ler motivo=#{motivo}#{com_detalhe} " \
                      "paginas=#{paginas&.total.inspect}")
    Resultado.recusado(Resultado::NAO_DEU, motivo: motivo, paginas_total: paginas&.total, paginas_enviadas: enviadas.map(&:numero))
  end
end
