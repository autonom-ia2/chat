import { carregarCatalogo, useCatalogo } from '../catalogo';
import AutomacoesAPI from 'dashboard/api/autonomia/automacoes';

// #3477 — o catálogo fica na memória pela vida da página, mas o anúncio novo
// que chegou depois tem de aparecer na lista quando o editor abre.
vi.mock('dashboard/api/autonomia/automacoes', () => ({
  default: { passos: vi.fn() },
}));

const resposta = anuncios => ({
  data: {
    operadores: [],
    passos: [],
    valores: [{ caminho: 'card.anuncio' }, { caminho: 'contato.nome' }],
    anuncios,
  },
});
const nomesDoCatalogo = () =>
  useCatalogo()
    .catalogo.value.valores.find(v => v.caminho === 'card.anuncio')
    .opcoes.map(o => o.valor);

describe('carregarCatalogo e a lista de anúncios', () => {
  it('guarda o catálogo e só troca a lista de anúncios quando o editor pede', async () => {
    AutomacoesAPI.passos.mockResolvedValueOnce(resposta(['Seguro auto']));
    await carregarCatalogo();
    expect(nomesDoCatalogo()).toEqual(['Seguro auto']);

    await carregarCatalogo();
    expect(AutomacoesAPI.passos).toHaveBeenCalledTimes(1);

    AutomacoesAPI.passos.mockResolvedValueOnce(
      resposta(['Seguro auto', 'Apartamento Jardim'])
    );
    await carregarCatalogo({ renovarAnuncios: true });

    expect(AutomacoesAPI.passos).toHaveBeenCalledTimes(2);
    expect(nomesDoCatalogo()).toEqual(['Seguro auto', 'Apartamento Jardim']);
  });
});
