import prettier from 'eslint-config-prettier';
import globals from 'globals';
import tseslint from 'typescript-eslint';

export default tseslint.config(
	{ ignores: ['node_modules/', '.wrangler/'] },
	tseslint.configs.recommended,
	{
		rules: {
			eqeqeq: ['error', 'always'],
			// A log line could hold something about a caller.
			'no-console': 'error',
		},
	},
	{ files: ['tools/**'], languageOptions: { globals: globals.node } },
	prettier,
);
