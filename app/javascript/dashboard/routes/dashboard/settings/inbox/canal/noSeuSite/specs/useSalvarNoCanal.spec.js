// #3669 — cada cartão salva só os próprios campos, com "Desfazer" e "Tentar de novo".
import { useSalvarNoCanal } from '../useSalvarNoCanal';

const dispatch = vi.hoisted(() => vi.fn());
vi.mock('vuex', () => ({ useStore: () => ({ dispatch }) }));

describe('useSalvarNoCanal', () => {
  beforeEach(() => dispatch.mockReset());

  it('sends only the card fields, then undoes with the previous values', async () => {
    dispatch.mockResolvedValue();
    const s = useSalvarNoCanal(() => 3);

    expect(
      await s.salvar({ widget_color: '#0E9F6E' }, { widget_color: '#1F93FF' })
    ).toBe(true);
    expect(dispatch).toHaveBeenLastCalledWith('inboxes/updateInbox', {
      id: 3,
      formData: false,
      widget_color: '#0E9F6E',
    });
    expect(s.estado.value).toBe('salvo');
    expect(s.podeDesfazer()).toBe(true);

    expect(await s.desfazer()).toBe(true);
    expect(dispatch).toHaveBeenLastCalledWith('inboxes/updateInbox', {
      id: 3,
      formData: false,
      widget_color: '#1F93FF',
    });
    expect(s.estado.value).toBe('desfeito');
    expect(s.podeDesfazer()).toBe(false);
  });

  it('shows the error and tries the same save again', async () => {
    dispatch.mockRejectedValueOnce(new Error('rede')).mockResolvedValue();
    const s = useSalvarNoCanal(() => 3);

    expect(await s.salvar({ welcome_title: 'Oi' })).toBe(false);
    expect(s.estado.value).toBe('erro');

    expect(await s.tentarDeNovo()).toBe(true);
    expect(dispatch).toHaveBeenCalledTimes(2);
    expect(dispatch.mock.calls[1][1]).toMatchObject({ welcome_title: 'Oi' });
    expect(s.estado.value).toBe('salvo');
    expect(s.podeDesfazer()).toBe(false);
  });

  it('sends one save at a time, in the order of the taps, and keeps undo on the last one', async () => {
    let terminarPrimeiro;
    dispatch
      .mockImplementationOnce(
        () =>
          new Promise(resolve => {
            terminarPrimeiro = resolve;
          })
      )
      .mockResolvedValue();
    const s = useSalvarNoCanal(() => 3);

    const primeiro = s.salvar(
      { reply_time: 'in_a_day' },
      { reply_time: 'in_a_few_minutes' }
    );
    const segundo = s.salvar(
      { widget_color: '#E11D48' },
      { widget_color: '#1F93FF' }
    );
    await Promise.resolve();
    expect(dispatch).toHaveBeenCalledTimes(1);

    terminarPrimeiro();
    await Promise.all([primeiro, segundo]);
    expect(dispatch).toHaveBeenCalledTimes(2);
    expect(dispatch.mock.calls[1][1]).toMatchObject({
      widget_color: '#E11D48',
    });

    await s.desfazer();
    expect(dispatch).toHaveBeenLastCalledWith('inboxes/updateInbox', {
      id: 3,
      formData: false,
      widget_color: '#1F93FF',
    });
  });
});
