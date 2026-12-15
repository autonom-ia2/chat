// Menu Prospecção da barra lateral: Buscar leads, Listas e o atalho
// Configurações (#682, pedido do Rodrigo), como no Orth. O atalho leva à mesma
// página de Configurações > Prospecção, que continua lá. Quem decide se o menu
// aparece é a Sidebar (admin ou permissão de prospecção, com a conta ligada);
// o atalho ainda passa pela permissão da própria rota, como a entrada de
// Configurações.
const SETTINGS_ROUTES = [
  'settings_prospecting_index',
  'autonomia_prospecting_settings',
];

// #2692 — com a flag prospeccao_nova (protótipo), o menu abre as telas novas:
// "Achar empresas" (só quem busca), "Suas buscas" e, desde a fase 5 (#2697),
// "Para chamar" (a fila, para todos que veem a Prospecção). Desde a F6
// (#2775), as listas moram na aba "Suas listas" de "Suas buscas", e a página
// Listas antiga sai deste menu; a rota dela continua existindo (e no menu de
// sempre, com a flag desligada).
// Configurações saem do menu lateral e continuam em Configurações da conta.
const ACHAR_ROUTES = [
  'autonomia_prospecting_achar',
  'autonomia_prospecting_achar_buscas',
  'autonomia_prospecting_achar_busca',
  'autonomia_prospecting_achar_nova',
  'autonomia_prospecting_achar_listas',
  'autonomia_prospecting_achar_lista',
  'autonomia_prospecting_para_chamar',
];

const acharItems = ({ podeBuscar, t, accountScopedRoute }) => [
  {
    name: 'Prospecting',
    label: t('SIDEBAR.PROSPECTING'),
    icon: 'i-lucide-search',
    activeOn: ACHAR_ROUTES,
    // Na fase 1: Achar empresas, Suas buscas e Listas (decisão da rodada 3);
    // a fila entrou com a fase 5, quando passou a abrir fora da demonstração;
    // Listas saiu com a F6 (#2775).
    children: [
      ...(podeBuscar
        ? [
            {
              name: 'Prospecting Achar',
              label: t('PROSPECTING_ACHAR.MENU.ACHAR'),
              to: accountScopedRoute('autonomia_prospecting_achar'),
              // A lista logo depois de buscar também marca "Achar empresas".
              activeOn: [
                'autonomia_prospecting_achar',
                'autonomia_prospecting_achar_nova',
              ],
            },
          ]
        : []),
      {
        name: 'Prospecting Buscas',
        label: t('PROSPECTING_ACHAR.MENU.BUSCAS'),
        to: accountScopedRoute('autonomia_prospecting_achar_buscas'),
        // A aba "Suas listas" (#2775) também marca "Suas buscas".
        activeOn: [
          'autonomia_prospecting_achar_buscas',
          'autonomia_prospecting_achar_busca',
          'autonomia_prospecting_achar_listas',
          'autonomia_prospecting_achar_lista',
        ],
      },
      {
        name: 'Prospecting Para Chamar',
        label: t('PROSPECTING_ACHAR.MENU.FILA'),
        to: accountScopedRoute('autonomia_prospecting_para_chamar'),
        activeOn: ['autonomia_prospecting_para_chamar'],
      },
    ],
  },
];

// #3912 PR 2: sem a Prospecção e com a oferta (só quem administra, `soAOfertaDaProspeccao`), o mesmo item leva à
// oferta, sem filhos: a pessoa acha a Prospecção onde ela vai ficar.
const ofertaItems = ({ t, accountScopedRoute }) => [
  {
    name: 'Prospecting',
    label: t('SIDEBAR.PROSPECTING'),
    icon: 'i-lucide-search',
    to: accountScopedRoute('autonomia_prospecting_oferta'),
    activeOn: ['autonomia_prospecting_oferta'],
  },
];

export const prospectingSidebarItems = ({
  isVisible,
  t,
  accountScopedRoute,
  novaOn = false,
  podeBuscar = false,
  oferta = false,
}) => {
  if (!isVisible) return oferta ? ofertaItems({ t, accountScopedRoute }) : [];
  if (novaOn) return acharItems({ podeBuscar, t, accountScopedRoute });

  return [
    {
      name: 'Prospecting',
      label: t('SIDEBAR.PROSPECTING'),
      icon: 'i-lucide-search',
      activeOn: [
        'autonomia_prospecting_search',
        'autonomia_prospecting_lists',
        ...SETTINGS_ROUTES,
      ],
      children: [
        {
          name: 'Prospecting Search',
          label: t('SIDEBAR.PROSPECTING_SEARCH'),
          to: accountScopedRoute('autonomia_prospecting_search'),
          activeOn: ['autonomia_prospecting_search'],
        },
        {
          name: 'Prospecting Lists',
          label: t('SIDEBAR.PROSPECTING_LISTS'),
          to: accountScopedRoute('autonomia_prospecting_lists'),
          activeOn: ['autonomia_prospecting_lists'],
        },
        {
          name: 'Prospecting Settings',
          label: t('SIDEBAR.PROSPECTING_SETTINGS'),
          to: accountScopedRoute('settings_prospecting_index'),
          activeOn: SETTINGS_ROUTES,
        },
      ],
    },
  ];
};
