// #3408 — a lupa da conversa: as mais antigas são da palavra da lista na tela, e uma busca nova vence as páginas a
// mais que estavam a caminho.
import BuscaNaConversaAPI from 'dashboard/api/buscaNaConversa';
import { ESTADOS, useBuscaNaConversa } from '../busca/useBuscaNaConversa';

vi.mock('dashboard/api/buscaNaConversa', () => ({
  default: { buscar: vi.fn() },
}));

const pagina = (ids, temMais = false) => ({
  data: { payload: ids.map(id => ({ id })), tem_mais: temMais },
});

const adiada = () => {
  let responder;
  const promessa = new Promise(resolve => {
    responder = resolve;
  });
  return { promessa, responder };
};

describe('useBuscaNaConversa', () => {
  const busca = useBuscaNaConversa();

  beforeEach(() => {
    BuscaNaConversaAPI.buscar.mockReset();
    busca.trocouDeConversa(null);
    busca.abrir(7);
  });

  it('pede as mais antigas com a palavra da lista, mesmo com outra no campo', async () => {
    BuscaNaConversaAPI.buscar.mockResolvedValueOnce(pagina([30, 20], true));
    busca.texto.value = 'boleto';
    await busca.buscar();

    BuscaNaConversaAPI.buscar.mockResolvedValueOnce(pagina([10]));
    busca.texto.value = 'carne';
    await busca.carregarMais();

    expect(BuscaNaConversaAPI.buscar).toHaveBeenLastCalledWith(7, {
      q: 'boleto',
      antesDe: 20,
    });
    expect(busca.resultados.value.map(({ id }) => id)).toEqual([30, 20, 10]);
  });

  it('a busca nova vence a página a mais que estava a caminho', async () => {
    BuscaNaConversaAPI.buscar.mockResolvedValueOnce(pagina([30, 20], true));
    busca.texto.value = 'boleto';
    await busca.buscar();

    const mais = adiada();
    BuscaNaConversaAPI.buscar.mockReturnValueOnce(mais.promessa);
    const carregando = busca.carregarMais();

    BuscaNaConversaAPI.buscar.mockResolvedValueOnce(pagina([99]));
    busca.texto.value = 'carne';
    await busca.buscar();
    mais.responder(pagina([10]));
    await carregando;

    expect(busca.estado.value).toBe(ESTADOS.ACHOU);
    expect(busca.textoDosResultados.value).toBe('carne');
    expect(busca.resultados.value.map(({ id }) => id)).toEqual([99]);
    expect(busca.carregandoMais.value).toBe(false);
  });

  it('enquanto a busca nova não volta, não pede mais da antiga', async () => {
    BuscaNaConversaAPI.buscar.mockResolvedValueOnce(pagina([30, 20], true));
    busca.texto.value = 'boleto';
    await busca.buscar();

    const nova = adiada();
    BuscaNaConversaAPI.buscar.mockReturnValueOnce(nova.promessa);
    busca.texto.value = 'carne';
    const buscando = busca.buscar();
    await busca.carregarMais();
    nova.responder(pagina([99]));
    await buscando;

    expect(BuscaNaConversaAPI.buscar).toHaveBeenCalledTimes(2);
    expect(busca.resultados.value.map(({ id }) => id)).toEqual([99]);
  });
});
