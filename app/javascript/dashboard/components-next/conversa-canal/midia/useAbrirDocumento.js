// O toque que abre o documento (#3466), igual no cartão com a cara do WhatsApp e no
// cartão comum dos outros canais: PDF no visualizador do painel, foto na galeria, no
// celular o visualizador do aparelho, e o resto baixa (comoAbrirDocumento).
import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useSnakeCase } from 'dashboard/composables/useTransformKeys';
import { useMessageContext } from '../../message/provider.js';
import { dataEHoraDaMensagem, idiomaDoPainel } from '../dataDaConversa';
import { useFuso } from '../pele';
import { baixarPeloLink } from './enderecoParaBaixar';
import { comoAbrirDocumento } from './comoAbrirDocumento';

// `anexo` e `nome`: refs. `botaoAbrir`: para onde o foco volta ao fechar; sem ele,
// volta para quem estava com o foco quando o documento abriu.
export const useAbrirDocumento = ({ anexo, nome, botaoAbrir = null }) => {
  const { locale } = useI18n();
  const { sender, createdAt } = useMessageContext();
  const fuso = useFuso();

  const modo = computed(() => comoAbrirDocumento(anexo.value));
  const aberto = ref(false);
  const peloTeclado = ref(false);
  let quemAbriu = null;

  // "Carlos • 7 de dez. de 2026, 14:32", no fuso da conta e no idioma do painel.
  const detalhe = computed(() =>
    [
      sender?.value?.name,
      createdAt?.value &&
        dataEHoraDaMensagem(
          createdAt.value,
          fuso.value,
          idiomaDoPainel(locale.value)
        ),
    ]
      .filter(Boolean)
      .join(' • ')
  );

  // A galeria só mostra anexo de imagem: a foto-documento entra nela como imagem, com
  // quem mandou e quando, sozinha (as setas não andam para as fotos da conversa).
  const fotoParaGaleria = computed(() => ({
    ...useSnakeCase(anexo.value),
    file_type: 'image',
    sender: sender?.value,
    created_at: createdAt?.value,
  }));

  // Quem arrasta o mouse para copiar o nome do arquivo não quer abri-lo.
  const selecionandoNoCartao = evento => {
    const selecao = window.getSelection?.();
    return (
      Boolean(selecao?.toString()) &&
      Boolean(evento?.currentTarget?.contains?.(selecao.anchorNode))
    );
  };

  // `detail` 0: o "clique" veio do teclado (Enter/Espaço num botão).
  const tocar = evento => {
    const { dataUrl } = anexo.value;
    if (!dataUrl || selecionandoNoCartao(evento)) return;
    if (modo.value === 'pdf' || modo.value === 'imagem') {
      quemAbriu = document.activeElement;
      peloTeclado.value = evento?.detail === 0;
      aberto.value = true;
    } else if (modo.value === 'aba') {
      window.open(dataUrl, '_blank', 'noopener,noreferrer');
    } else {
      baixarPeloLink({ url: dataUrl, nome: nome.value });
    }
  };

  const fechar = () => {
    aberto.value = false;
    (botaoAbrir?.value || quemAbriu)?.focus?.();
    quemAbriu = null;
  };

  return { modo, aberto, peloTeclado, detalhe, fotoParaGaleria, tocar, fechar };
};
