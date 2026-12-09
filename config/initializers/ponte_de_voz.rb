# A ponte de voz (#3530) roda só no processo dela (bin/ponte_de_voz). Os arquivos que carregam a gem async ao serem
# lidos ficam fora do eager_load: o servidor e a conexão (`require 'async'` no topo) e a ponte, que aponta para a conexão
# no corpo da classe. Assim o web e o worker não carregam a async. O bin/ponte_de_voz os carrega ao subir. Arquivo novo
# da ponte que leia a async no topo entra nesta lista.
ia = Rails.root.join('enterprise/app/services/waha/ligacoes/ia')
Rails.autoloaders.main.do_not_eager_load(ia.join('servidor.rb'), ia.join('ponte.rb'), ia.join('conexao.rb'))
