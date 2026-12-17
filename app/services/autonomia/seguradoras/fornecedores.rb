# OS FORNECEDORES DOS AGENTES CONTRATADOS (#3273): o registro único do que muda de um fornecedor para outro no acesso do
# corretor. Cada modelo do catálogo (`Contratados::MODELOS`) diz o seu fornecedor em `seguradora`; aqui está, por
# fornecedor:
# - `campos`: o que a tela pede, na ordem da tela. `nome` é o nome do parâmetro na API e na tela; `coluna` é a coluna
#   cifrada do acesso (`AcessoDaSeguradora`) que o guarda; `segredo` vai como foi digitado (o espaço pode ser parte dele),
#   o resto sem os espaços das pontas; `alfanumerico` (#3273) guarda e confere só letras maiúsculas e dígitos (o CNPJ
#   da Justos: desde julho de 2026 a Receita emite CNPJ com letras);
# - `codigos`: os valores aceitos em `motivo` do acesso (os códigos de erro do cliente HTTP do fornecedor);
# - `conferencia`: a classe que confere as credenciais na hora (`.new(credenciais).call -> { estado:, motivo:,
#   capacidades: }`, com `credenciais` em chave string), pelo nome, para o registro não carregar o cliente HTTP. O
#   `estado` é `ok`, `recusado` ou `NAO_CONFERIDO` (o fornecedor não julgou o acesso: sem resposta ou pedido que ele não
#   aceitou); o vocabulário é deste contrato, e a conferência de cada fornecedor o lê daqui;
# - `comissao` (opcional; ausente = o fornecedor não tem comissão escolhida pela corretora): a faixa em pontos percentuais
#   e o padrão quando a corretora não escolheu. Leitura só por `Fornecedores.comissao`.
module Autonomia::Seguradoras::Fornecedores
  NAO_CONFERIDO = 'nao_conferido'.freeze

  CATALOGO = {
    'universal' => {
      campos: [{ nome: 'login', coluna: :login }.freeze, { nome: 'senha', coluna: :senha, segredo: true }.freeze].freeze,
      codigos: Autonomia::Seguradoras::Universal::Codigos::TODOS,
      conferencia: 'Autonomia::Seguradoras::Universal::Conferencia'
    }.freeze,
    # A Justos (#3273): o `broker_id` e o CNPJ da corretora nas mesmas colunas cifradas do acesso (nenhum dos dois é
    # segredo digitado: o `broker_id` vai sem os espaços das pontas, o CNPJ só com letras maiúsculas e dígitos).
    'justos' => {
      campos: [{ nome: 'broker_id', coluna: :login }.freeze, { nome: 'cnpj', coluna: :senha, alfanumerico: true }.freeze].freeze,
      codigos: Autonomia::Seguradoras::Justos::Codigos::TODOS,
      conferencia: 'Autonomia::Seguradoras::Justos::Conferencia',
      comissao: { faixa: 10..25, padrao: 10 }.freeze
    }.freeze,
    # A Akad (#3967): o usuário e a senha da corretora no portal.
    'akad' => {
      campos: [{ nome: 'login', coluna: :login }.freeze, { nome: 'senha', coluna: :senha, segredo: true }.freeze].freeze,
      codigos: Autonomia::Seguradoras::Akad::Codigos::TODOS,
      conferencia: 'Autonomia::Seguradoras::Akad::Conferencia'
    }.freeze
  }.freeze

  module_function

  def chaves
    CATALOGO.keys
  end

  def campos(fornecedor)
    CATALOGO.fetch(fornecedor)[:campos]
  end

  def codigos(fornecedor)
    CATALOGO.fetch(fornecedor)[:codigos]
  end

  def conferencia(fornecedor)
    CATALOGO.fetch(fornecedor)[:conferencia].constantize
  end

  # -> `{ faixa:, padrao: }` da comissão do fornecedor, ou nil (a Universal não tem). Fornecedor desconhecido levanta.
  def comissao(fornecedor)
    CATALOGO.fetch(fornecedor)[:comissao]
  end

  # O fornecedor do modelo do catálogo. Modelo desconhecido levanta (`KeyError`): só contratado chega aqui.
  def do_modelo(chave_do_modelo)
    Autonomia::Agents::Contratados::MODELOS.fetch(chave_do_modelo)[:seguradora]
  end
end
