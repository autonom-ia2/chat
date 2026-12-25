import { mount } from '@vue/test-utils';
import BarraDoGuia from '../BarraDoGuia.vue';

vi.mock('vue-i18n', () => ({ useI18n: () => ({ t: chave => chave }) }));
vi.mock('dashboard/api/autonomiaGuide', () => ({ default: {} }));

describe('BarraDoGuia', () => {
  let wrapper;
  const campo = () => wrapper.find('input').element;
  const tem = nome => wrapper.find(`[aria-label$="${nome}"]`).exists();

  beforeEach(async () => {
    wrapper = mount(BarraDoGuia, {
      attachTo: document.body,
      global: { stubs: { AudioRecorder: true } },
    });
    await wrapper.setProps({ noCampo: '81.403.412/0001-75' });
  });
  afterEach(() => wrapper.unmount());

  it('o que não abriu volta ao campo, pronto para trocar, e dá para falar', async () => {
    await wrapper.vm.focar();

    expect(campo().value).toBe('81.403.412/0001-75');
    expect([campo().selectionStart, campo().selectionEnd]).toEqual([0, 18]);
    expect(tem('.FALAR')).toBe(true);
    expect(tem('.ENVIAR')).toBe(false);
  });

  const selecao = () => [campo().selectionStart, campo().selectionEnd];

  it('no celular, o primeiro toque seleciona tudo e mostra a seta', async () => {
    expect(document.activeElement).not.toBe(campo());
    await wrapper.find('input').trigger('click');

    expect(selecao()).toEqual([0, 18]);
    expect(tem('.ENVIAR')).toBe(true);

    // O segundo põe o cursor onde ela tocou.
    campo().setSelectionRange(17, 17);
    await wrapper.find('input').trigger('click');
    expect(selecao()).toEqual([17, 17]);

    await wrapper.find('form').trigger('submit');
    expect(wrapper.emitted('falar')).toEqual([['81.403.412/0001-75']]);
  });

  it('com o teclado ainda aberto, volta já selecionado', async () => {
    campo().focus();
    await wrapper.find('form').trigger('submit');
    await wrapper.setProps({ noCampo: '' });
    await wrapper.setProps({ noCampo: '81.403.412/0001-75' });
    await wrapper.vm.$nextTick();

    expect(selecao()).toEqual([0, 18]);
    expect(tem('.FALAR')).toBe(true);
  });

  it('corrigiu: envia, e o campo fica vazio', async () => {
    await wrapper.find('input').setValue('81.403.412/0001-74');
    expect(tem('.ENVIAR')).toBe(true);
    await wrapper.find('form').trigger('submit');

    expect(wrapper.emitted('falar')).toEqual([['81.403.412/0001-74']]);
    expect(campo().value).toBe('');
  });

  it('não apaga o que ela já estava escrevendo', async () => {
    await wrapper.setProps({ noCampo: '' });
    await wrapper.find('input').setValue('Vendo pneu');
    await wrapper.setProps({ noCampo: '81.403.412/0001-75' });

    expect(campo().value).toBe('Vendo pneu');
  });
});
