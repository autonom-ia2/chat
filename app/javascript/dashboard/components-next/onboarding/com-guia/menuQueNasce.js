import { ref } from 'vue';

// O menu lateral nasce aos poucos no primeiro acesso (#4087): cada área entra
// quando o Guia monta a parte dela. Aqui ficam os nomes dos itens que já
// nasceram; null é o menu inteiro, o de sempre.
export const jaNasceram = ref(null);

// O item que o Guia está montando agora.
export const aquiNoMenu = ref(null);

export const nasceu = item =>
  jaNasceram.value === null || jaNasceram.value.includes(item.name);

export const mostrarNoMenu = (nomes, aqui) => {
  jaNasceram.value = nomes;
  aquiNoMenu.value = aqui || null;
};
