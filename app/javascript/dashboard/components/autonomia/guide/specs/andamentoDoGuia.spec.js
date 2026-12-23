import { emitter } from 'shared/helpers/mitt';
import { BUS_EVENTS } from 'shared/constants/busEvents';
import {
  andamentoDaBusca,
  andamentoDoPedido,
  esperarBusca,
  esquecerAndamento,
  ouvirAndamento,
} from '../andamentoDoGuia';

const chegou = dados =>
  emitter.emit(BUS_EVENTS.GUIDE_PEDIDO_ANDAMENTO, {
    pedido_id: 'p1',
    rodada: 1,
    ...dados,
  });
const texto = () => andamentoDoPedido('p1')?.texto;

describe('andamentoDoGuia', () => {
  beforeEach(() => {
    vi.useFakeTimers();
    ouvirAndamento();
    esquecerAndamento('p1');
  });

  afterEach(() => vi.useRealTimers());

  it('junta os pedaços do texto, sem repetir o que chega duas vezes', () => {
    chegou({ de: 0, texto: 'Você tem ' });
    chegou({ de: 9, texto: '12 conversas' });
    chegou({ de: 9, texto: '12 conversas' });

    expect(texto()).toBe('Você tem 12 conversas');
  });

  it('com um pedaço perdido, espera a busca trazer o texto inteiro', () => {
    chegou({ de: 0, texto: 'Você ' });
    chegou({ de: 9, texto: '12 conversas' });
    expect(texto()).toBe('Você ');

    andamentoDaBusca('p1', {
      andamento: { rodada: 1, texto: 'Você tem 12 conversas' },
    });
    expect(texto()).toBe('Você tem 12 conversas');

    chegou({ de: 21, texto: ' abertas' });
    expect(texto()).toBe('Você tem 12 conversas abertas');
  });

  it('a busca atrasada não encurta o texto nem volta a etapa', () => {
    chegou({ de: 0, texto: 'Você tem 12' });
    andamentoDaBusca('p1', { andamento: { rodada: 1, texto: 'Você' } });
    andamentoDaBusca('p1', {
      andamento: { rodada: 1, etapa: 'ler_da_conta' },
    });
    andamentoDaBusca('p1', { andamento: { rodada: 0, texto: 'Outro texto' } });

    expect(texto()).toBe('Você tem 12');
  });

  it('na rodada nova, o texto fica na tela até o novo começar', () => {
    chegou({ de: 0, texto: 'Primeira' });
    andamentoDaBusca('p1', { andamento: { rodada: 2, texto: 'S' } });
    expect(texto()).toBe('S');
    chegou({ rodada: 1, de: 8, texto: ' atrasada' });
    expect(texto()).toBe('S');
    chegou({ rodada: 3, de: 0, texto: 'Terceira' });
    expect(texto()).toBe('Terceira');
  });

  it('a etapa diz a ferramenta e o que ela lê', () => {
    chegou({ etapa: 'ler_da_conta', sobre: 'contacts' });

    expect(andamentoDoPedido('p1')).toMatchObject({
      etapa: 'ler_da_conta',
      sobre: 'contacts',
      texto: '',
    });
  });

  describe('a hora da próxima busca', () => {
    const espera = { semAviso: 1500, comAviso: 5000 };
    const buscar = () => {
      const hora = vi.fn();
      esperarBusca('p1', espera).then(hora);
      return hora;
    };

    it('o fim avisado pelo cabo busca na hora, mesmo chegando antes', async () => {
      const hora = buscar();
      chegou({ fim: true });
      await vi.advanceTimersByTimeAsync(0);
      expect(hora).toHaveBeenCalled();

      esquecerAndamento('p1');
      chegou({ fim: true });
      const adiantada = buscar();
      await vi.advanceTimersByTimeAsync(0);
      expect(adiantada).toHaveBeenCalled();
    });

    it('fica mais rara com o cabo vivo, e volta ao ritmo quando ele cai', async () => {
      chegou({ etapa: 'juntando' });
      const comCabo = buscar();
      await vi.advanceTimersByTimeAsync(1500);
      expect(comCabo).not.toHaveBeenCalled();
      await vi.advanceTimersByTimeAsync(3500);
      expect(comCabo).toHaveBeenCalled();

      emitter.emit(BUS_EVENTS.WEBSOCKET_DISCONNECT);
      const semCabo = buscar();
      await vi.advanceTimersByTimeAsync(1500);
      expect(semCabo).toHaveBeenCalled();
    });
  });
});
