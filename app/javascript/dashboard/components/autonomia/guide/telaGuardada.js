// Configurações e Campanhas guardam as telas abertas (keep-alive). Refazer uma
// tela ali não pode apagar as outras: só ela ganha uma versão nova, e o que a
// pessoa deixou pela metade nas guardadas continua (#4084).
import { onBeforeUnmount, onMounted, reactive } from 'vue';

const versoes = reactive({});
let molduras = 0;

// Para a moldura que guarda as telas: a versão da tela deste endereço.
export const useVersaoDaTela = () => {
  onMounted(() => {
    molduras += 1;
  });
  onBeforeUnmount(() => {
    molduras -= 1;
  });
  return endereco => versoes[endereco] || 0;
};

// Devolve `false` quando a tela aberta não está numa moldura dessas.
export const refazerTelaGuardada = endereco => {
  if (!molduras) return false;
  versoes[endereco] = (versoes[endereco] || 0) + 1;
  return true;
};
