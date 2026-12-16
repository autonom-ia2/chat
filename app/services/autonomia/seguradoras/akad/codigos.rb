# Os códigos que a Akad devolve ao nosso cliente HTTP (#3967): os valores de `motivo` do acesso
# (Autonomia::Agents::AcessoDaSeguradora) e os códigos de erro do cliente. Só constantes.
# - ACESSO_RECUSADO: o usuário ou a senha da corretora, só no login;
# - SEM_PERMISSAO: o login passou e a Akad recusou a chamada; não é a senha da corretora;
# - CNPJ_NAO_ENCONTRADO: o CNPJ de quem pede a garantia não existe na Receita, segundo a Akad;
# - SEGURADO_NAO_ACEITO: a Akad não cota para quem pede a garantia.
module Autonomia::Seguradoras::Akad::Codigos
  ACESSO_RECUSADO = 'acesso_recusado'.freeze
  SEM_PERMISSAO = 'sem_permissao'.freeze
  PEDIDO_INVALIDO = 'pedido_invalido'.freeze
  INDISPONIVEL = 'indisponivel'.freeze
  CNPJ_NAO_ENCONTRADO = 'cnpj_nao_encontrado'.freeze
  SEGURADO_NAO_ACEITO = 'segurado_nao_aceito'.freeze
  TODOS = [ACESSO_RECUSADO, SEM_PERMISSAO, PEDIDO_INVALIDO, INDISPONIVEL, CNPJ_NAO_ENCONTRADO, SEGURADO_NAO_ACEITO].freeze
end
