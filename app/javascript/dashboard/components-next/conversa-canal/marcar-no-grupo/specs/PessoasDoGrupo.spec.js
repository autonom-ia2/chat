import { flushPromises, mount } from '@vue/test-utils';
import { reactive } from 'vue';
import VueDOMPurifyHTML from 'vue-dompurify-html';
import { withFullI18n } from 'test-i18n';
import AvisoSemPessoas from '../AvisoSemPessoas.vue';
import PessoasDoGrupo from '../PessoasDoGrupo.vue';
import { prepararPessoas } from '../marcacoes';

withFullI18n('pt_BR');

vi.mock('dashboard/composables/store', () => ({
  useMapGetter: () => ({ value: false }),
}));

// Pessoas, números e códigos inventados.
const PESSOAS = prepararPessoas(
  [
    { id: '1@lid', name: 'Ana Souza', phone_number: '+5511900000001' },
    { id: '2@lid', name: 'Bruno Lima', phone_number: '+5511900000002' },
    { id: '3@lid', name: '<img src=x onerror=alert(1)>', phone_number: null },
    { id: '4@lid', name: null, phone_number: '+5511900000004' },
    {
      id: '5@lid',
      name: 'Ciro Lima',
      phone_number: '+5511900000005',
      salvo_como: 'Marcos <b>Antigo</b>',
    },
  ],
  () => ''
);

describe('PessoasDoGrupo', () => {
  let tela;
  let grupo;

  const abrir = (estado = {}, searchKey = '') => {
    grupo = reactive({
      pessoas: PESSOAS,
      falhou: false,
      carregar: vi.fn(),
      ...estado,
    });
    tela = mount(PessoasDoGrupo, {
      props: { grupo, searchKey, caretPosition: { top: 0, height: 20 } },
      attachTo: document.body,
      global: { plugins: [VueDOMPurifyHTML] },
    });
  };
  const lista = () => document.querySelector('[data-popover-content]');
  const buscar = async texto => {
    const campo = lista().querySelector('input');
    campo.value = texto;
    campo.dispatchEvent(new Event('input'));
    await flushPromises();
  };

  afterEach(() => {
    tela.unmount();
    document.body.innerHTML = '';
  });

  it('mostra nome e telefone, busca e devolve a pessoa escolhida', async () => {
    abrir();
    expect(grupo.carregar).toHaveBeenCalledTimes(1);
    expect(lista().textContent).toContain('+55 11 90000-0002');

    await buscar('bru');
    expect(lista().textContent).not.toContain('Ana Souza');
    document.dispatchEvent(new KeyboardEvent('keydown', { key: 'Enter' }));
    await flushPromises();
    expect(tela.emitted('select')[0][0]).toMatchObject({ id: '2@lid' });
  });

  it('mostra o nome que a conversa mostra, com o do painel e o telefone embaixo (#3743)', async () => {
    abrir();
    await buscar('marcos');

    expect(lista().textContent).toContain('Ciro Lima');
    expect(lista().textContent).toContain(
      'Salvo como Marcos <b>Antigo</b> · +55 11 90000-0005'
    );
    expect(lista().querySelector('b')).toBeNull();
    expect(lista().textContent).not.toContain('Bruno Lima');
    document.dispatchEvent(new KeyboardEvent('keydown', { key: 'Enter' }));
    await flushPromises();
    expect(tela.emitted('select')[0][0]).toMatchObject({
      id: '5@lid',
      rotulo: '@Ciro Lima',
    });
  });

  it('nome vindo de fora aparece como texto, nunca como HTML', () => {
    abrir();

    expect(lista().querySelector('img[src="x"]')).toBeNull();
    expect(lista().textContent).toContain('<img src=x onerror=alert(1)>');
  });

  it('enquanto carrega, diz o que está fazendo', () => {
    abrir({ pessoas: null });

    expect(lista().textContent).toContain('Carregando as pessoas do grupo…');
  });

  it('Enter enquanto carrega só fecha, devolve o que foi digitado e não envia', async () => {
    const enviar = vi.fn();
    document.addEventListener('keydown', enviar);
    const enter = () =>
      document.body.dispatchEvent(
        new KeyboardEvent('keydown', { key: 'Enter', bubbles: true })
      );
    abrir({ pessoas: null }, 'marcos tudo bem');
    enter();
    expect(tela.emitted('close')).toEqual([['marcos tudo bem']]);
    expect(enviar).not.toHaveBeenCalled();

    tela.unmount();
    enter();
    expect(enviar).toHaveBeenCalledTimes(1);
    document.removeEventListener('keydown', enviar);
  });

  it('não carregou: fecha sozinha e devolve o que foi digitado', async () => {
    abrir({ pessoas: null }, 'an');
    grupo.falhou = true;
    await flushPromises();

    expect(tela.emitted('close')).toEqual([['an']]);
  });

  it('grupo sem ninguém para mostrar: explica por quê e oferece continuar', () => {
    abrir({ pessoas: [] });
    expect(lista().textContent).toContain(
      'Ainda não dá para marcar ninguém aqui.'
    );
    expect(lista().textContent).not.toContain('Ninguém com esse nome');
    expect(lista().textContent).toContain('Continuar escrevendo');
  });

  it('ninguém com esse nome: oferece continuar, e um espaço já segue a frase', async () => {
    abrir();
    await buscar('zeca');
    expect(lista().textContent).toContain('Ninguém com esse nome na lista.');
    expect(lista().textContent).toContain('Continuar escrevendo');
    expect(tela.emitted('close')).toBeUndefined();

    await buscar('zeca ');
    expect(tela.emitted('close')).toEqual([['zeca ']]);
  });

  it.each(['+55 11 90000-0002', '(11) 90000-0002', '11 90000 0002'])(
    'telefone digitado letra por letra acha a pessoa: %s',
    async numero => {
      abrir();
      for (let fim = 1; fim <= numero.length; fim += 1)
        // eslint-disable-next-line no-await-in-loop
        await buscar(numero.slice(0, fim));

      expect(tela.emitted('close')).toBeUndefined();
      expect(lista().textContent).toContain('Bruno Lima');
      expect(lista().textContent).not.toContain('Ana Souza');
    }
  );

  it('"10 horas" não é telefone: o espaço seguinte segue a frase', async () => {
    abrir();
    await buscar('10 ');
    expect(tela.emitted('close')).toBeUndefined();
    await buscar('10 horas ');
    expect(tela.emitted('close')).toEqual([['10 horas ']]);
  });

  it('o primeiro toque fora só fecha a lista, inclusive no botão de enviar', async () => {
    const enviar = vi.fn();
    const botao = document.createElement('button');
    botao.addEventListener('click', enviar);
    // O campo muda o cursor e fecha a lista neste momento, antes do click.
    botao.addEventListener('mousedown', enviar);
    document.body.appendChild(botao);
    abrir();

    const apertar = () =>
      botao.dispatchEvent(new MouseEvent('mousedown', { bubbles: true }));
    apertar();
    expect(tela.emitted('close')).toBeUndefined();
    botao.click();
    expect(tela.emitted('close')).toHaveLength(1);
    expect(enviar).not.toHaveBeenCalled();

    tela.unmount();
    apertar();
    botao.click();
    expect(enviar).toHaveBeenCalledTimes(2);
  });
});

it('o aviso diz que a mensagem vai sem marcar, e como tentar de novo', () => {
  expect(mount(AvisoSemPessoas).text()).toBe(
    'A lista de pessoas não abriu. A mensagem vai, mas sem marcar ninguém. Para tentar de novo, digite @.'
  );
});
