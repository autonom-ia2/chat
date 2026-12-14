# Kit de demo (#2140): lista, uma por linha, as extensões que o db/schema.rb habilita (`enable_extension "x"`).
# O no_m2.sh cria cada uma como postgres antes do schema:load, que roda com a role da demo (sem superuser).
# Desde o Rails 8 o schema escreve o nome com o schema na frente (`enable_extension "pg_catalog.plpgsql"`), como o
# próprio Rails cria: `CREATE EXTENSION ... SCHEMA pg_catalog` (#3557). A linha sai "<extensão> [<schema>]".
File.foreach(ARGV.fetch(0), encoding: 'UTF-8') do |linha|
  partes = linha.strip.split('"')
  next unless partes[0] == 'enable_extension ' && partes[1]

  schema, _, nome = partes[1].rpartition('.')
  puts [nome, schema].reject(&:empty?).join(' ')
end
