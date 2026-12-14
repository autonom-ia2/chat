module Autonomia
  module Agents
    module Knowledge
      module Processors
        # Mapa source_type -> classe de processador: Processors::Dispatcher.for(source).
        # #1426 — o atalho `Processors.for` saiu: ele só existia depois de este arquivo carregar, e com
        # carga sob demanda (dev, teste) o primeiro uso quebrava com NoMethodError.
        class Dispatcher
          MAP = {
            'link' => Link,
            'txt'  => Text,
            'md'   => Markdown,
            'json' => Json,
            'pdf'  => Pdf,
            'xlsx' => Xlsx,
            'csv'  => Csv,
            'docx' => Docx,
            'pptx' => Pptx,
            'foto' => Foto
          }.freeze

          # #3543 — o site colado na base de um agente, com a flag rag_site_todo, é lido inteiro (Site); sem ela, só a página.
          def self.for(source)
            return Site.new(source) if Site.aplica?(source)

            klass = MAP[source.source_type.to_s]
            raise Base::UnsupportedFormat, "unsupported_source_type: #{source.source_type}" if klass.nil?

            klass.new(source)
          end
        end
      end
    end
  end
end
