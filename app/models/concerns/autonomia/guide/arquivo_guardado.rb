# O arquivo tirado ou trocado pelo Guia espera o prazo do desfazer (#4085).
#
# O vínculo (ActiveStorage::Attachment) já entra no caderno pelos callbacks, menos no `purge`, que o apaga por SQL
# direto: aqui ele também se anota. E o arquivo em si só some depois que o prazo de desfazer passa. Se a pessoa desfez,
# o vínculo está de volta, e o ActiveStorage não apaga arquivo em uso.
module Autonomia::Guide::ArquivoGuardado
  FOLGA = 1.hour

  module NoVinculo
    def delete
      return super unless ::Autonomia::Guide::Diario.ativo? && persisted?

      ::Autonomia::Guide::Diario.antes_de_apagar(self)
      super.tap { ::Autonomia::Guide::Diario.depois_de_apagar(self) }
    end
  end

  module NoArquivo
    def purge
      ::Autonomia::Guide::Diario.ativo? ? purge_later : super
    end

    def purge_later
      return super unless ::Autonomia::Guide::Diario.ativo?

      ActiveStorage::PurgeJob.set(wait: ::Autonomia::Guide::Execucao::PRAZO + FOLGA).perform_later(self)
    end
  end
end
