import { effectScope, nextTick, ref } from 'vue';
import { useGuideHighlight } from 'dashboard/store/modules/guideHighlight';
import { usePrimeiraConversaDoGuia } from '../usePrimeiraConversaDoGuia';

vi.mock('vue-i18n', () => ({ useI18n: () => ({ t: chave => chave }) }));

const contagens = (me, unassigned) => [
  { key: 'me', count: me },
  { key: 'unassigned', count: unassigned },
  { key: 'all', count: me + unassigned },
];

describe('usePrimeiraConversaDoGuia', () => {
  let escopo;
  let lista;
  let guia;

  beforeEach(() => {
    lista = {
      listaVazia: ref(true),
      abas: ref(contagens(0, 0)),
      semAbas: ref(false),
      abaAtiva: ref('me'),
      caixas: ref([{ channel_type: 'Channel::Whatsapp' }]),
    };
    lista.abrirAba = vi.fn(aba => {
      lista.abaAtiva.value = aba;
    });
    escopo = effectScope();
    guia = escopo.run(() => usePrimeiraConversaDoGuia(lista));
  });
  afterEach(() => {
    escopo.stop();
    useGuideHighlight().clear();
  });

  const acender = async () => {
    useGuideHighlight().show('conversations-list', { fica: true });
    await nextTick();
  };

  it('abre a aba que tem conversa, e não insiste se a pessoa volta', async () => {
    lista.abas.value = contagens(0, 1);
    await nextTick();
    expect(lista.abrirAba).not.toHaveBeenCalled();

    await acender();
    expect(lista.abrirAba.mock.calls).toEqual([['unassigned']]);

    lista.abaAtiva.value = 'me';
    await nextTick();
    expect(lista.abrirAba).toHaveBeenCalledTimes(1);

    await acender();
    expect(lista.abrirAba).toHaveBeenCalledTimes(2);
  });

  it('a primeira conversa chega em outra aba: a lista abre nela', async () => {
    await acender();
    expect(lista.abrirAba).not.toHaveBeenCalled();

    lista.abas.value = contagens(0, 1);
    await nextTick();
    expect(lista.abrirAba).toHaveBeenCalledWith('unassigned');
  });

  it('com a lista filtrada, não troca de aba nem diz que falta conversa', async () => {
    lista.semAbas.value = true;
    lista.abas.value = contagens(0, 1);
    await acender();
    expect(lista.abrirAba).not.toHaveBeenCalled();
    expect(guia.comoChega.value).toBe('');
  });

  it('sem conversa nenhuma, diz como a primeira chega', async () => {
    expect(guia.nenhumaConversa.value).toBe(true);
    expect(guia.comoChega.value).toBe('');

    await acender();
    expect(guia.comoChega.value).toBe(
      'LISTA_DE_CONVERSAS.VAZIA.PRIMEIRA_NO_WHATSAPP'
    );

    lista.caixas.value = [{ channel_type: 'Channel::Email' }];
    expect(guia.comoChega.value).toBe('LISTA_DE_CONVERSAS.VAZIA.PRIMEIRA');

    lista.caixas.value = [];
    expect(guia.comoChega.value).toBe('');
  });
});
