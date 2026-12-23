# O que o Guia sabe de uma empresa no primeiro acesso (#4087). `descricao` e `trecho` são texto do site dela: DADO de
# terceiro, para o modelo ler marcado como tal. Só vai na empresa clara: a candidata pode ser de outra pessoa.
Onboarding::Empresa::Achada = Struct.new(:nome, :atividade, :cidade, :uf, :cnpj, :site, :descricao, :trecho, keyword_init: true) do
  def self.de(nome:, cadastro: nil, site: nil)
    new(nome: nome || cadastro&.nome || Onboarding::Empresa::Nome.para_mostrar(site&.titulo).presence, site: site&.dominio,
        descricao: site&.descricao, trecho: site&.trecho, **do_cadastro(cadastro))
  end

  def candidata
    self.class.new(**to_h, descricao: nil, trecho: nil)
  end

  def self.do_cadastro(cadastro)
    return {} if cadastro.nil?

    { atividade: cadastro.atividade, cidade: cadastro.cidade, uf: cadastro.uf, cnpj: cadastro.cnpj }
  end
end
