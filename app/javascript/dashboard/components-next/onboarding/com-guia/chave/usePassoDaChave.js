import { computed } from 'vue';
import { useLocalStorage } from '@vueuse/core';

export const PASSOS = ['ENTRAR', 'CREDITO', 'COLAR'];
export const SITE = {
  ENTRAR: 'https://platform.openai.com/',
  CREDITO: 'https://platform.openai.com/settings/organization/billing/overview',
  COLAR: 'https://platform.openai.com/api-keys',
};

// Toda chave da OpenAI começa assim, e é comprida.
const COMECO = 'sk-';
export const MINIMO = 20;
const LETRAS = 'abcdefghijklmnopqrstuvwxyz0123456789-_';

// Aspas, vírgula ou quebra de linha que vieram junto ficam de fora.
const ateOFim = parte => {
  const fim = [...parte].findIndex(
    letra => !LETRAS.includes(letra.toLowerCase())
  );
  return fim < 0 ? parte : parte.slice(0, fim);
};

// A chave que está no texto, mesmo colada em outra coisa ("chave:sk-..."). Uma
// palavra comum com o mesmo pedaço é curta demais para ser uma.
export const chaveNoTexto = texto =>
  texto
    .split(' ')
    .filter(parte => parte.includes(COMECO))
    .map(parte => ateOFim(parte.slice(parte.indexOf(COMECO))))
    .find(parte => parte.length >= MINIMO);

// O texto com `rotulo` no lugar de cada chave.
export const semChaves = (texto, rotulo) => {
  const chave = chaveNoTexto(texto);
  return chave ? semChaves(texto.replace(chave, rotulo), rotulo) : texto;
};

export const abrirSite = passo =>
  window.open(SITE[passo], '_blank', 'noopener');

// Em que passo ela está, e se já abriu o site dele. Fica no aparelho: no
// celular, a volta da OpenAI recarrega esta tela, e quem deixou para depois
// continua de onde parou.
export const usePassoDaChave = conta => {
  const guardado = useLocalStorage(`primeiros-passos-chave:${conta}`, {
    passo: 'ENTRAR',
    abriu: false,
  });
  const passo = computed(() =>
    PASSOS.includes(guardado.value.passo) ? guardado.value.passo : 'ENTRAR'
  );
  const ir = (proximo, jaAbriu = false) => {
    guardado.value = { passo: proximo, abriu: jaAbriu };
  };
  return {
    passo,
    numero: computed(() => PASSOS.indexOf(passo.value) + 1),
    abriu: computed(() => guardado.value.abriu),
    abrir: () => {
      abrirSite(passo.value);
      guardado.value = { passo: passo.value, abriu: true };
    },
    ir,
    seguir: () => ir(PASSOS[PASSOS.indexOf(passo.value) + 1]),
    esquecer: () => ir('ENTRAR'),
  };
};
