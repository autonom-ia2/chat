# De quem é cada página do PDF que pode trazer a apólice de mais alguém (#4184): o que é de outra pessoa não responde ao cliente.
# Quem inclui (Carteira::Coberturas::Procura) traz `@todas` e `@paginas`, `@apolice`, `@outros_segurados`, `lidas`, `documento` e
# `documento_do_pdf`.
module Carteira::Coberturas::DonoDaPagina
  private

  # Só o PDF que a leitura garantiu que é todo dele dispensa isto: a corretora disse que o PDF é deste seguro, e não que não traz mais ninguém.
  # A IA vendo a apólice de outro segurado, a página é de quem tem o CPF nela, na última antes dela que tem algum ou, no começo do arquivo,
  # na primeira depois, e só serve a que é dele e de mais ninguém: onde uma acaba e a outra começa, não se sabe de quem é cada linha.
  # Ela não vendo, pode ter errado: a página só com o CPF de outra pessoa não responde, e a sem CPF segue a anterior (`de_outro_contrato?`).
  def de_outra_pessoa?(pagina)
    return false if lidas['so_dele']
    return de_quem(pagina) != [documento_do_pdf || o_unico_cpf] if @outros_segurados

    documentos_na(pagina).any? ? !dele?(pagina) : de_outro_contrato?(pagina)
  end

  def de_quem(pagina)
    a_que_diz(pagina) { |uma| documentos_na(uma).any? }&.then { |dona| documentos_na(dona).uniq }
  end

  # Com o CPF de mais alguém junto, ou sem saber qual dos `deles` é o segurado, só com o número desta apólice: no PDF do casal, ele é o
  # condutor na apólice da esposa.
  def dele?(pagina)
    documentos = documentos_na(pagina)
    documentos.intersect?(deles) && ((documentos | deles).one? || com_o_numero?(pagina) || @todas.none? { |uma| com_o_numero?(uma) })
  end

  # A página do condutor tem o CPF dele e o número desta apólice, e não cala as seguintes; a que abre a apólice de outra pessoa, não tem.
  def de_outro_contrato?(pagina)
    dona = a_que_diz(pagina) { |uma| com_o_numero?(uma) || documentos_na(uma).any? }
    dona.present? && !com_o_numero?(dona) && !dele?(dona)
  end

  # Ela mesma, a última antes dela ou, no começo do arquivo, a primeira depois.
  def a_que_diz(pagina, &)
    antes, depois = @todas.partition { |uma| uma.numero <= pagina.numero }
    (antes.reverse + depois).find(&)
  end

  # Com a pontuação do cadastro ou com outra: a planilha traz "05312600040301", e o PDF, "0531.26.0004030-1".
  def com_o_numero?(pagina)
    chave = @apolice.numero_chave.to_s.downcase
    escritos = pagina.tokens.blocos + pagina.tokens.blocos_emendados_no_separador
    chave.present? && (escritos.any? { |bloco| bloco.delete(Carteira::Chave::FORA_LETRA_E_DIGITO) == chave } ||
                       Carteira::Leitor::Ancora.new([pagina]).codigo(@apolice.numero).present?)
  end

  # O CPF do segurado. Sem saber qual é (o PDF conferido com outro documento), os da primeira página que tem o número desta apólice.
  def deles
    @deles ||= [documento_do_pdf || o_unico_cpf].compact.presence ||
               @todas.find { |uma| com_o_numero?(uma) && documentos_na(uma).any? }.then { |capa| capa ? documentos_na(capa) : [] }
  end

  # O CNPJ da seguradora e o da corretora estão em toda página: dos CNPJ, só conta o do segurado.
  def documentos_na(pagina)
    numeros = pagina.tokens.numeros.compact + pagina.tokens.documentos_em_pedacos
    numeros.select { |numero| numero == documento || cpf?(numero) }
  end

  def cpf?(numero) = numero.length == Carteira::Leitor::Tokens::TAMANHO_DO_CPF && Relacionamentos::NumeroDeDocumento.guardado(numero).valido?

  def o_unico_cpf
    cpfs = @paginas.flat_map { |pagina| documentos_na(pagina) }.uniq
    cpfs.first if cpfs.one?
  end
end
