# #3793 (PR 5): a conferência do IMAP ou do SMTP falhou. A mensagem continua a de sempre (o formulário técnico mostra
# ela); o `codigo` diz à tela nova o motivo, para ela explicar cada um com o próprio texto e o próprio conserto:
# - `entrada_senha`/`saida_senha`: o servidor recusou o login (senha errada, IMAP desligado no provedor, senha de app);
# - `entrada_servidor`/`saida_servidor`: o servidor não respondeu (nome, porta ou segurança);
# - `saida_recusou`: o servidor de saída respondeu, mas recusou o envio;
# - `entrada_falhou`/`saida_falhou`: o resto.
class EmailConexao::FalhaNoTeste < StandardError
  attr_reader :codigo

  def initialize(message, codigo)
    super(message)
    @codigo = codigo
  end
end
